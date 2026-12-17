<?php

namespace Tests\Feature\Control;

use App\Filament\Resources\Institutions\Pages\ListInstitutions;
use App\Filament\Resources\Institutions\Pages\ViewInstitution;
use App\Models\Institution;
use App\Models\User;
use Filament\Actions\Testing\TestAction;
use Filament\Facades\Filament;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Livewire\Livewire;
use Tests\TestCase;

/** Control center: language schools and academies are reviewed from the owner's ID card. */
class InstitutionPanelTest extends TestCase
{
    use ControlTestHelpers;
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seedAccess();
        $this->actingAs($this->superAdmin());
        Filament::setCurrentPanel(Filament::getPanel('control'));
    }

    private function institution(array $extra = []): Institution
    {
        $owner = User::create(['name' => 'Owner', 'email' => uniqid() . '@example.com', 'password' => 'Password123!', 'role' => 'institution']);

        return Institution::create($extra + ['owner_id' => $owner->id, 'type' => 'academy', 'name' => 'Code Academy', 'id_document_path' => 'institution_ids/1/card.jpg']);
    }

    public function test_an_institution_is_approved_from_the_queue_and_rejected_with_a_reason(): void
    {
        $a = $this->institution();
        $b = $this->institution(['name' => 'Second']);

        Livewire::test(ListInstitutions::class)
            ->assertCanSeeTableRecords([$a, $b])
            ->callAction(TestAction::make('approveInstitution')->table($a));
        $this->assertSame(Institution::STATUS_APPROVED, $a->fresh()->status);

        Livewire::test(ViewInstitution::class, ['record' => $b->getRouteKey()])
            ->assertSee('Second')
            ->callAction('rejectInstitution', ['reason' => ''])
            ->assertHasActionErrors(['reason' => 'required']);
        Livewire::test(ViewInstitution::class, ['record' => $b->getRouteKey()])
            ->callAction('rejectInstitution', ['reason' => 'البطاقة غير واضحة'])
            ->assertHasNoActionErrors();
        $this->assertSame(Institution::STATUS_REJECTED, $b->fresh()->status);
    }

    public function test_an_institution_without_an_id_card_cannot_be_approved(): void
    {
        $institution = $this->institution(['id_document_path' => null]);

        Livewire::test(ViewInstitution::class, ['record' => $institution->getRouteKey()])
            ->assertActionHidden('approveInstitution');
    }
}
