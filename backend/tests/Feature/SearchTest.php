<?php

namespace Tests\Feature;

use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\Institution;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\Search\SearchText;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Tests\Feature\Control\ControlTestHelpers;
use Tests\TestCase;

/** One box that finds people and places from the first letter. */
class SearchTest extends TestCase
{
    use ControlTestHelpers;
    use RefreshDatabase;

    private function teacher(string $name, array $extra = []): User
    {
        return $this->makeUser('teacher', ['name' => $name] + $extra);
    }

    private function cohort(User $teacher, string $name, array $extra = []): StudyCohort
    {
        return StudyCohort::create($extra + ['teacher_id' => $teacher->id, 'name' => $name, 'subject' => 'الرياضيات', 'academic_level' => '3AS', 'is_active' => true, 'included_sessions_count' => 4, 'monthly_price' => 2000]);
    }

    private function school(string $name, string $type = 'language_school', string $status = 'approved'): Institution
    {
        return Institution::create(['owner_id' => $this->makeUser('institution')->id, 'type' => $type, 'name' => $name, 'status' => $status, 'city' => 'قسنطينة']);
    }

    /** @return list<string> */
    private function names(string $q, string $type = ''): array
    {
        return collect($this->getJson('/api/v1/search?q=' . rawurlencode($q) . ($type ? "&type={$type}" : ''))->assertOk()->json('data'))->pluck('name')->all();
    }

    public function test_one_letter_lists_every_account_that_begins_with_it(): void
    {
        foreach (['Yacine Brahimi', 'Yousra Amrani', 'ياسين قاسي', 'Karim Yahi', 'Mehdi Zennir'] as $name) {
            $this->teacher($name);
        }
        $this->school('Youth Academy', 'academy');

        // First those whose name begins with it, then a family name; also in Arabic letters
        $this->assertSame(['Yacine Brahimi', 'Yousra Amrani', 'Youth Academy', 'Karim Yahi', 'ياسين قاسي'], $this->names('y'));
        // Same letters first, then the names that begin with the same sounds
        $this->assertSame(['ياسين قاسي', 'Yacine Brahimi', 'Yousra Amrani'], $this->names('ياس'));
        $this->assertSame(['ياسين قاسي', 'Yacine Brahimi'], $this->names('ياسين'));
        $this->assertSame(['Yacine Brahimi', 'ياسين قاسي'], $this->names('yac'));
        $this->assertSame([], $this->names('...'));
    }

    public function test_names_are_found_in_the_other_alphabet_and_with_other_vowels(): void
    {
        $pairs = ['Mehdi' => 'مهدي', 'Khaled' => 'خالد', 'Cherif' => 'شريف', 'Djamel' => 'جمال', 'Youcef' => 'يوسف', 'Mohamed' => 'محمد', 'Karima' => 'كريمة', 'Omar' => 'عمر', 'Benali' => 'بن علي', 'Abdelkader' => 'عبد القادر', 'Ouahab' => 'وهاب'];
        foreach ($pairs as $latin => $arabic) {
            $this->assertSame(SearchText::sound(SearchText::normalize($latin)), SearchText::sound(str_replace(' ', '', SearchText::normalize($arabic))), $latin);
            $this->teacher($arabic);
        }
        $this->assertSame(['مهدي'], $this->names('mehdi'));
        $this->assertSame(['مهدي'], $this->names('mahdi'));
        $this->assertSame(['بن علي'], $this->names('benali'));
        $this->assertSame(['عبد القادر'], $this->names('abdelk'));
        $this->teacher('Chérif Zineb');
        $this->assertContains('Chérif Zineb', $this->names('cherif zi'));
        $this->assertSame(['Chérif Zineb'], $this->names('zineb cher'));
    }

    public function test_subjects_schools_and_cohorts_are_found_after_the_names(): void
    {
        $teacher = $this->teacher('أمين', ['teaching_subjects' => ['الرياضيات']]);
        $this->cohort($teacher, 'فوج النخبة');
        $this->school('القاسمي للغات');
        $this->school('أكاديمية قيد المراجعة', 'academy', 'pending');

        $this->assertSame(['أمين', 'فوج النخبة'], $this->names('رياض'));
        $this->assertSame(['أمين', 'فوج النخبة'], $this->names('maths'));
        $this->assertSame(['فوج النخبة'], $this->names('رياض', 'cohort'));
        $this->assertSame(['القاسمي للغات'], $this->names('قاسمي'));
        $this->assertSame(['القاسمي للغات'], $this->names('', 'school'));
        $this->assertSame([], $this->names('', 'academy'));
    }

    public function test_private_details_are_neither_searched_nor_returned(): void
    {
        $teacher = $this->teacher('أمين', ['email' => 'secretbox@pindofuture.test', 'phone' => '0555123456']);
        $this->makeUser('student', ['name' => 'Zakaria']);
        $this->assertSame([], $this->names('secretbox'));
        $this->assertSame([], $this->names('0555123456'));
        $this->assertSame([], $this->names('zakaria'));
        $body = $this->getJson('/api/v1/search?q=' . rawurlencode('أمين'))->getContent();
        $this->assertStringNotContainsString('secretbox', $body);
        $this->assertStringNotContainsString('_keywords', $body);
        $teacher->forceFill(['suspended_at' => now()])->save();
        $this->assertSame([], $this->names('أمين'));
    }

    public function test_live_classes_come_first_and_say_who_can_enter(): void
    {
        $this->teacher('Yacine A');
        $live = $this->teacher('Yacine Z');
        $cohort = $this->cohort($live, 'فوج');
        $session = ClassroomSession::create(['user_id' => $live->id, 'cohort_id' => $cohort->id, 'title' => 'مراجعة الدوال', 'status' => 'active', 'scheduled_at' => now()->subMinutes(10), 'duration_minutes' => 90]);
        ClassroomSession::create(['user_id' => $live->id, 'cohort_id' => $cohort->id, 'title' => 'مراجعة قديمة', 'status' => 'ended', 'scheduled_at' => now()->subDay()]);
        $this->assertSame('Yacine Z', $this->names('yacine')[0]);
        $this->assertSame(['مراجعة الدوال'], $this->names('مراجعة', 'live'));
        $this->assertSame(['مراجعة الدوال'], $this->names('', 'live'));

        $url = '/api/v1/search?type=live';
        $this->getJson($url)->assertJsonPath('data.0.can_join', false)->assertJsonPath('data.0.session_id', $session->session_id);
        $student = $this->makeUser('student');
        CohortMember::create(['cohort_id' => $cohort->id, 'student_id' => $student->id, 'status' => 'active', 'live_access' => true, 'library_access' => false, 'ends_at' => now()->addWeek()]);
        $this->actingAs($student, 'sanctum')->getJson($url)->assertJsonPath('data.0.can_join', true);
    }

    public function test_results_come_in_pages_and_a_new_name_is_found_at_once(): void
    {
        foreach (range(1, 25) as $i) {
            $this->teacher("Samir {$i}");
        }
        $first = $this->getJson('/api/v1/search?q=s')->assertJsonPath('total', 25)->assertJsonPath('has_more', true)->json('data');
        $second = $this->getJson('/api/v1/search?q=s&offset=20')->assertJsonPath('has_more', false)->json('data');
        $this->assertCount(25, array_unique(array_column([...$first, ...$second], 'id')));

        User::where('name', 'Samir 1')->first()->update(['name' => 'Walid']);
        $this->assertSame(['Walid'], $this->names('wal'));
        $this->getJson('/api/v1/search?type=nope')->assertStatus(422);
    }

    public function test_typing_costs_no_query_per_account(): void
    {
        foreach (range(1, 30) as $i) {
            $this->cohort($this->teacher("Nabil {$i}"), "فوج {$i}");
        }
        $this->names('n');
        DB::enableQueryLog();
        $this->names('na');
        $this->assertLessThanOrEqual(2, count(DB::getQueryLog()));
    }
}
