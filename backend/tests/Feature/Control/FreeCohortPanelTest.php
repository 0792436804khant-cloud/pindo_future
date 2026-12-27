<?php

namespace Tests\Feature\Control;

use App\Filament\Resources\Cohorts\CohortResource;
use App\Filament\Resources\Cohorts\Pages\ListCohorts;
use App\Filament\Resources\Cohorts\Pages\ViewCohort;
use App\Models\CohortFreeAgreement;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\Cohorts\FreeCohortService;
use Filament\Actions\Testing\TestAction;
use Filament\Facades\Filament;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Livewire\Livewire;
use Tests\TestCase;

/** Control center: a free cohort opens with the administration's agreement. */
class FreeCohortPanelTest extends TestCase
{
    use ControlTestHelpers;
    use RefreshDatabase;

    private User $teacher;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seedAccess();
        $this->teacher = $this->makeUser('teacher', ['wilaya' => 25]);
        $this->actingAs($this->superAdmin());
        Filament::setCurrentPanel(Filament::getPanel('control'));
    }

    private function cohort(string $name, float $price = 0): StudyCohort
    {
        return StudyCohort::create(['teacher_id' => $this->teacher->id, 'name' => $name, 'subject' => 'رياضيات', 'academic_level' => '3AS', 'is_active' => true, 'monthly_price' => $price])->refresh();
    }

    public function test_the_queue_shows_only_free_cohorts_and_opens_one(): void
    {
        [$free, $paid] = [$this->cohort('فوج مجاني'), $this->cohort('فوج مدفوع', 2500)];
        $this->assertSame('1', CohortResource::getNavigationBadge());

        Livewire::test(ListCohorts::class)->assertCanSeeTableRecords([$free, $paid])
            ->assertActionHidden(TestAction::make('approveFree')->table($paid))
            ->set('activeTab', 'free_waiting')->assertCanSeeTableRecords([$free])->assertCanNotSeeTableRecords([$paid])
            ->callAction(TestAction::make('approveFree')->table($free));
        $this->assertSame('approved', $free->fresh()->free_status);
        $this->assertNull(CohortResource::getNavigationBadge());
        $this->get('/control')->assertOk();
    }

    public function test_terms_are_written_and_kept_in_the_history(): void
    {
        $cohort = $this->cohort('فوج مجاني');
        $page = fn () => Livewire::test(ViewCohort::class, ['record' => $cohort->getRouteKey()]);

        $page()->callAction('proposeFreeTerms', []);
        $this->assertSame('pending', $cohort->fresh()->free_status, 'empty terms are not sent');
        $page()->callAction('proposeFreeTerms', ['terms' => 'حصة كل أسبوع', 'max_students' => 40, 'until' => today()->addMonth()->toDateString()])->assertHasNoActionErrors();
        $this->assertSame('terms', $cohort->fresh()->free_status);
        $page()->assertSee('حصة كل أسبوع')->assertSee('أقصى عدد للتلاميذ: 40');

        app(FreeCohortService::class)->acceptTerms($cohort, $this->teacher);
        $this->assertSame(40, $cohort->fresh()->free_max_students);
        $page()->assertSee($this->teacher->name)->assertActionHidden('approveFree')->assertActionVisible('rejectFree');

        $page()->callAction('rejectFree', ['reason' => ''])->assertHasActionErrors(['reason' => 'required']);
        $page()->callAction('rejectFree', ['reason' => 'لم تُحترم الشروط'])->assertHasNoActionErrors();
        $this->assertSame('لم تُحترم الشروط', CohortFreeAgreement::sole()->review_note);
    }

    public function test_staff_without_the_permission_or_the_region_cannot_decide(): void
    {
        $cohort = $this->cohort('فوج مجاني');
        $this->flushSession();
        $this->actingAs($this->staff(['operations_manager'], wilayas: [16]));
        $this->get('/control/cohorts')->assertOk()->assertDontSee('فوج مجاني');
        $this->assertNull(CohortResource::getNavigationBadge());
        $this->flushSession();
        $this->actingAs($this->staff(['finance'], email: 'finance@pindofuture.test'));
        $this->get('/control/cohorts/' . $cohort->id)->assertForbidden();
    }
}
