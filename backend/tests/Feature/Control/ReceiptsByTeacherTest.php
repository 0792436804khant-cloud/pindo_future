<?php

namespace Tests\Feature\Control;

use App\Filament\Resources\Receipts\Pages\ListReceipts;
use App\Filament\Resources\Receipts\Pages\ViewReceipt;
use App\Filament\Resources\Subscriptions\Pages\ListSubscriptions;
use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\Course;
use App\Models\Institution;
use App\Models\Order;
use App\Models\StudyCohort;
use App\Models\TeacherEarning;
use App\Models\User;
use App\Services\Payments\PaidProduct;
use Filament\Facades\Filament;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Livewire\Livewire;
use Tests\TestCase;

/** Control center: among many receipts, each one shows its teacher, and one teacher's can be seen alone. */
class ReceiptsByTeacherTest extends TestCase
{
    use ControlTestHelpers;
    use RefreshDatabase;

    private User $amine;

    private User $sara;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seedAccess();
        $this->actingAs($this->superAdmin());
        Filament::setCurrentPanel(Filament::getPanel('control'));
        $this->amine = $this->makeUser('teacher', ['name' => 'أمين بوزيد']);
        $this->sara = $this->makeUser('teacher', ['name' => 'سارة قاسي']);
    }

    private function cohort(User $teacher, string $name = 'فوج 3 ثانوي', array $extra = []): StudyCohort
    {
        return StudyCohort::create($extra + [
            'teacher_id' => $teacher->id, 'name' => $name, 'subject' => 'الرياضيات', 'academic_level' => '3AS',
            'is_active' => true, 'monthly_price' => 2000, 'included_sessions_count' => 4,
        ]);
    }

    private function receipt(?StudyCohort $cohort, array $extra = []): Order
    {
        return Order::create($extra + [
            'user_id' => $this->makeUser('student')->id, 'cohort_id' => $cohort?->id, 'package_type' => 'live_only',
            'amount' => 2000, 'currency' => 'DZD', 'status' => 'pending', 'payment_method' => 'BaridiMob', 'receipt_image_path' => 'receipts/x.jpg',
        ]);
    }

    public function test_receipts_of_cohorts_with_the_same_name_are_told_apart(): void
    {
        $a = $this->receipt($this->cohort($this->amine));
        $b = $this->receipt($this->cohort($this->sara));
        $c = $this->receipt($a->cohort);

        Livewire::test(ListReceipts::class)
            ->assertCanSeeTableRecords([$a, $b, $c])
            ->assertTableColumnHasDescription('cohort.name', 'أمين بوزيد', $a)
            ->assertTableColumnHasDescription('cohort.name', 'سارة قاسي', $b)
            ->assertSee('بانتظار المراجعة: 2')
            ->filterTable('teacher', $this->amine->id)
            ->assertCanSeeTableRecords([$a, $c])->assertCanNotSeeTableRecords([$b])
            ->removeTableFilter('teacher')
            ->filterTable('cohort_id', $b->cohort_id)
            ->assertCanSeeTableRecords([$b])->assertCanNotSeeTableRecords([$a, $c]);
    }

    public function test_the_search_finds_a_teacher_without_leaving_the_status_filter(): void
    {
        $a = $this->receipt($this->cohort($this->amine));
        $b = $this->receipt($this->cohort($this->sara));
        $old = $this->receipt($a->cohort, ['status' => 'completed']);

        Livewire::test(ListReceipts::class)->searchTable('أمين')
            ->assertCanSeeTableRecords([$a])->assertCanNotSeeTableRecords([$b, $old]);
    }

    public function test_two_teachers_with_the_same_name_keep_separate_groups(): void
    {
        $twin = $this->makeUser('teacher', ['name' => $this->amine->name]);
        $this->receipt($this->cohort($this->amine));
        $this->receipt($this->cohort($this->amine, 'آخر'));
        $this->receipt($this->cohort($twin));

        Livewire::test(ListReceipts::class)->set('tableGrouping', 'teacher')->assertSee('بانتظار المراجعة: 2')->assertSee('بانتظار المراجعة: 1');
    }

    public function test_receipts_are_grouped_by_the_teachers_numbered_cohorts_and_their_offers(): void
    {
        $first = $this->cohort($this->amine);
        $this->cohort($this->sara);
        $second = $this->cohort($this->amine);
        $this->receipt($first);
        $this->receipt($second, ['package_type' => 'full_bundle', 'amount' => 2500]);
        $this->receipt($second, ['package_type' => 'library_only', 'amount' => 1000]);
        $this->receipt($second, ['package_type' => 'full_bundle', 'amount' => 2500, 'paid_amount' => 2000]);

        Livewire::test(ListReceipts::class)
            ->assertSeeInOrder(['أمين بوزيد ← الفوج 1 من 2', 'أمين بوزيد ← الفوج 2 من 2'])
            ->assertSee('بانتظار المراجعة: 3')->assertSee('المكتبة فقط بسعر')->assertSee('ناقص')
            ->set('tableGrouping', 'offer')->assertOk();
    }

    public function test_subscriptions_show_who_has_what_in_one_cohort(): void
    {
        $cohort = $this->cohort($this->amine);
        $member = fn (string $status, bool $live, bool $library, $ends) => CohortMember::create([
            'cohort_id' => $cohort->id, 'student_id' => $this->makeUser('student')->id, 'status' => $status, 'package_type' => 'full_bundle',
            'price_paid_dzd' => 2500, 'live_access' => $live, 'library_access' => $library, 'sessions_quota' => 4, 'ends_at' => $ends,
        ]);
        $both = $member('active', true, true, now()->addWeek());
        $live = $member('active', true, false, now()->addWeek());
        $library = $member('active', false, true, now()->addWeek());
        $ended = $member('active', true, true, now()->subDay());
        $waiting = $member('pending', false, false, null);
        $cancelled = $member('cancelled', false, false, null);
        $this->receipt($cohort, ['user_id' => $both->student_id, 'status' => 'completed', 'amount' => 2500, 'verified_amount' => 2600]);
        $all = compact('both', 'live', 'library', 'ended', 'waiting', 'cancelled');

        $list = Livewire::test(ListSubscriptions::class)->assertCanSeeTableRecords($all)
            ->assertSee('أمين بوزيد ← الفوج 1 من 1')->assertSee('المكتبة فقط (بدون حصص): 1')
            ->assertTableColumnStateSet('paid_total', 2600, $both);
        foreach ($all as $state => $record) {
            $list->filterTable('state', $state)->assertCanSeeTableRecords([$record])
                ->assertCanNotSeeTableRecords(array_diff_key($all, [$state => 1]));
        }
    }

    public function test_schools_courses_and_orders_without_a_teacher_are_shown_too(): void
    {
        $owner = $this->makeUser('institution');
        $school = Institution::create(['owner_id' => $owner->id, 'type' => 'academy', 'name' => 'أكاديمية النور', 'status' => 'approved']);
        $inSchool = $this->receipt($this->cohort($this->sara, 'برمجة', ['institution_id' => $school->id]));
        $course = Course::create(['teacher_id' => $this->amine->id, 'title' => 'دورة الصيف', 'slug' => 'summer', 'price' => 1000]);
        $ofCourse = $this->receipt(null, ['course_id' => $course->id]);
        $alone = $this->receipt(null);

        Livewire::test(ListReceipts::class)
            ->assertCanSeeTableRecords([$inSchool, $ofCourse, $alone])
            ->assertSee('أكاديمية النور')->assertSee('دورة الصيف')->assertSee('بلا أستاذ')
            ->assertTableColumnHasDescription('cohort.name', 'أمين بوزيد', $ofCourse);

        $csv = $this->get('/control-exports/orders')->assertOk()->streamedContent();
        $this->assertStringContainsString('أكاديمية النور', $csv);
        $this->assertStringContainsString('أمين بوزيد', $csv);
    }

    public function test_approving_pays_the_teacher_of_that_cohort(): void
    {
        $a = $this->receipt($this->cohort($this->amine));
        $b = $this->receipt($this->cohort($this->sara));

        Livewire::test(ViewReceipt::class, ['record' => $b->id])->callAction('approveReceipt', ['received' => 2000, 'arrived' => true]);

        $this->assertSame($this->sara->id, TeacherEarning::sole()->teacher_id);
        $this->assertSame('pending', $a->fresh()->status);
    }

    public function test_the_reviewer_sees_what_was_bought_and_who_receives_the_money(): void
    {
        $school = Institution::create(['owner_id' => $this->makeUser('institution')->id, 'type' => Institution::TYPE_ACADEMY, 'name' => 'أكاديمية النور', 'status' => 'approved', 'id_document_path' => 'x']);
        $cohort = $this->cohort($this->amine, 'فوج الأكاديمية', ['institution_id' => $school->id]);
        $session = ClassroomSession::create(['user_id' => $this->amine->id, 'cohort_id' => $cohort->id, 'title' => 'مراجعة الباك', 'status' => 'scheduled',
            'scheduled_at' => now()->addDay(), 'session_category' => 'extra_paid', 'extra_price_dzd' => 600]);
        $extra = $this->receipt($cohort, ['package_type' => 'extra_session', 'classroom_session_id' => $session->id, 'amount' => 600,
            'pricing_snapshot' => PaidProduct::extraSession($session->load('cohort'))->pricing, 'payment_metadata' => ['shown_price' => 500]]);
        $course = Course::create(['teacher_id' => $this->sara->id, 'title' => 'دورة الدوال', 'slug' => 'c1', 'price' => 1500, 'status' => 'published']);
        $forCourse = $this->receipt(null, ['course_id' => $course->id, 'package_type' => 'course', 'amount' => 1500]);

        Livewire::test(ListReceipts::class)
            ->assertSee('حصة إضافية')->assertSee('مراجعة الباك')
            ->filterTable('institution', $school->id)->assertCanSeeTableRecords([$extra])->assertCanNotSeeTableRecords([$forCourse])
            ->removeTableFilter('institution')
            ->filterTable('package_type', 'course')->assertCanSeeTableRecords([$forCourse])->assertCanNotSeeTableRecords([$extra]);
        Livewire::test(ViewReceipt::class, ['record' => $extra->id])->assertSee('أكاديمية النور')->assertSee('510')->assertSee('السعر الذي رآه التلميذ');
        Livewire::test(ViewReceipt::class, ['record' => $forCourse->id])->assertSee('دورة الدوال')->assertSee('سارة قاسي');
    }
}
