<?php

namespace Tests\Feature;

use App\Filament\Pages\Auth\ControlLogin;
use App\Models\Role;
use App\Models\User;
use Filament\Facades\Filament;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Livewire\Livewire;
use Tests\Feature\Control\ControlTestHelpers;
use Tests\TestCase;

/** The old Blade admin pages now lead to the Filament control center; its JSON endpoints stay protected. */
class AdminWebPanelSecurityTest extends TestCase
{
    use ControlTestHelpers;
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seedAccess();
        Filament::setCurrentPanel(Filament::getPanel('control'));
    }

    public function test_unauthenticated_users_cannot_access_admin_dashboard_or_api(): void
    {
        $this->get('/admin/dashboard')->assertRedirect('/admin/login');
        $this->get('/admin/login')->assertRedirect('/control/login');
        $this->get('/control')->assertRedirect('/control/login');
        $this->getJson('/admin/api/telemetry')->assertStatus(401);
        $this->postJson('/admin/api/teachers/1/approve')->assertStatus(401);
        $this->postJson('/admin/api/subscriptions/1/approve')->assertStatus(401);
        $this->postJson('/admin/api/sessions/1/terminate')->assertStatus(401);
    }

    public function test_student_cannot_access_admin_web_api(): void
    {
        $student = $this->makeUser(Role::STUDENT);

        $this->actingAs($student, 'web')->getJson('/admin/api/telemetry')->assertStatus(401);
        $this->assertSame(403, $this->actingAs($student, 'web')->get('/control')->status());
    }

    public function test_control_login_view_does_not_expose_credentials(): void
    {
        $this->get('/control/login')
            ->assertOk()
            ->assertDontSee('AdminPassword123!')
            ->assertDontSee('ملء بيانات الإدارة التجريبية');
    }

    public function test_authenticated_admin_reaches_the_control_center_and_telemetry(): void
    {
        $admin = $this->superAdmin();

        $this->actingAs($admin, 'web')->get('/admin/dashboard')->assertRedirect('/control');
        $this->actingAs($admin, 'web')->get('/control')->assertOk();
        $this->actingAs($admin, 'web')->getJson('/admin/api/telemetry')->assertOk()->assertJsonPath('status', 'success');
    }

    public function test_staff_web_api_needs_the_matching_permission(): void
    {
        $support = $this->staff(['support']);

        $this->actingAs($support, 'web')->postJson('/admin/api/payouts/1/approve')->assertForbidden();
    }

    public function test_control_login_locks_out_after_repeated_failures(): void
    {
        $this->superAdmin(['email' => 'locked.admin@pindofuture.test']);

        for ($i = 0; $i < ControlLogin::MAX_ATTEMPTS; $i++) {
            Livewire::test(ControlLogin::class)
                ->set('data.email', 'locked.admin@pindofuture.test')
                ->set('data.password', 'wrong-' . $i)
                ->call('authenticate')
                ->assertHasErrors('data.email');
        }

        // Even the correct password is refused while locked out.
        Livewire::test(ControlLogin::class)
            ->set('data.email', 'locked.admin@pindofuture.test')
            ->set('data.password', 'Secret-Pass-123')
            ->call('authenticate')
            ->assertHasErrors('data.email');
        $this->assertGuest('web');
        $this->assertSame(ControlLogin::MAX_ATTEMPTS, \App\Models\AdminAuditLog::where('action', 'security.login_failed')->count());
    }

    public function test_non_admin_account_cannot_sign_in_to_the_control_center(): void
    {
        $this->makeUser(Role::STUDENT, ['email' => 'plain.student@pindofuture.test']);

        Livewire::test(ControlLogin::class)
            ->set('data.email', 'plain.student@pindofuture.test')
            ->set('data.password', 'Secret-Pass-123')
            ->call('authenticate')
            ->assertHasErrors('data.email');
        $this->assertGuest('web');
    }
}
