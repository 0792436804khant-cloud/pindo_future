<?php

namespace Tests\Feature;

use App\Models\Role;
use App\Models\TeacherPlatform;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class TeacherSearchTest extends TestCase
{
    use RefreshDatabase;

    private int $n = 0;

    private function teacher(string $name, array $extra = []): User
    {
        $this->n++;

        return User::create(array_merge([
            'name' => $name,
            'email' => "teacher{$this->n}@example.test",
            'password' => 'Password123!',
            'role' => Role::TEACHER,
            'teacher_id' => 'T5000' . $this->n,
        ], $extra));
    }

    /** @return list<string> */
    private function search(string $query, string $extra = ''): array
    {
        return collect($this->getJson('/api/v1/teachers?q=' . rawurlencode($query) . $extra)->assertOk()->json('data'))
            ->pluck('name')->all();
    }

    public function test_a_full_name_is_found_whatever_the_case_or_word_order(): void
    {
        $this->teacher('Mehdi Zennir');
        $this->teacher('Mehdi Benali');

        $this->assertSame(['Mehdi Zennir'], $this->search('mehdi zennir'));
        $this->assertSame(['Mehdi Zennir'], $this->search('ZENNIR  Mehdi'));
        $this->assertSame(['Mehdi Zennir'], $this->search('zenn'));
        $this->assertEqualsCanonicalizing(['Mehdi Zennir', 'Mehdi Benali'], $this->search('mehdi'));
        $this->assertSame([], $this->search('mehdi khaled'));
    }

    public function test_arabic_names_match_without_hamza_or_ta_marbuta_differences(): void
    {
        $this->teacher('أسامة بن عيسى');

        $this->assertSame(['أسامة بن عيسى'], $this->search('اسامه'));
        $this->assertSame(['أسامة بن عيسى'], $this->search('عيسي'));
    }

    public function test_the_subject_headline_and_teacher_id_are_searched_too(): void
    {
        $math = $this->teacher('Prof One', ['teaching_subjects' => ['الرياضيات']]);
        $this->teacher('Prof Two', ['teaching_subjects' => ['الفيزياء']]);
        TeacherPlatform::create([
            'user_id' => $math->id,
            'headline' => 'أستاذ بكالوريا شعبة علوم تجريبية',
        ]);

        $this->assertSame(['Prof One'], $this->search('الرياضيات'));
        $this->assertSame(['Prof One'], $this->search('بكالوريا'));
        $this->assertSame(['Prof One'], $this->search($math->teacher_id));
    }

    public function test_suspended_teachers_are_hidden_and_the_limit_is_applied(): void
    {
        $this->teacher('Amine One');
        $this->teacher('Amine Two')->forceFill(['suspended_at' => now()])->save();
        $this->teacher('Amine Three');

        $this->assertEqualsCanonicalizing(['Amine One', 'Amine Three'], $this->search('amine'));
        $this->assertCount(1, $this->search('amine', '&limit=1'));
    }

    public function test_an_empty_query_still_lists_teachers(): void
    {
        $this->teacher('Someone');

        $this->assertSame(['Someone'], $this->search('   '));
    }
}
