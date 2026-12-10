<?php

namespace Tests\Feature\Control;

use App\Models\AdminAuditLog;
use App\Models\ClassroomSession;
use App\Models\LiveAlert;
use App\Models\Permission;
use App\Models\Role;
use App\Services\Admin\AdminActionException;
use App\Services\Admin\AuditLogger;
use App\Services\Admin\ImpersonationService;
use App\Services\Admin\StaffScopeService;
use App\Services\Admin\UserAdminService;
use Database\Seeders\AdminAccessSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Str;
use LogicException;
use PragmaRX\Google2FA\Google2FA;
use Tests\TestCase;

class ControlCenterSecurityTest extends TestCase
{
    use ControlTestHelpers;
    use RefreshDatabase;

    private const TOTP_SECRET = 'JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP';

    protected function setUp(): void
    {
        parent::setUp();
        $this->seedAccess();
    }

    /* ---------------------------------------------------------------- audit log */

    public function test_audit_log_is_append_only(): void
    {
        $admin = $this->superAdmin();
        app(AuditLogger::class)->log('test.action', $admin, ['a' => 1], ['a' => 2], 'reason', actor: $admin);
        $log = AdminAuditLog::firstOrFail();

        try {
            $log->update(['action' => 'tampered']);
            $this->fail('Updating an audit entry must be refused.');
        } catch (LogicException) {
        }
        try {
            $log->delete();
            $this->fail('Deleting an audit entry must be refused.');
        } catch (LogicException) {
        }

        // The database itself refuses changes that bypass the model.
        $this->expectException(\Illuminate\Database\QueryException::class);
        \DB::table('admin_audit_logs')->where('id', $log->id)->update(['action' => 'tampered']);
    }

    public function test_audit_log_never_stores_secrets(): void
    {
        $admin = $this->superAdmin();
        app(AuditLogger::class)->log('test.secret', $admin, [], ['password' => 'x', 'two_factor_secret' => 'y', 'name' => 'ok'], actor: $admin);

        $after = AdminAuditLog::where('action', 'test.secret')->firstOrFail()->after;
        $this->assertNotSame('x', $after['password'] ?? null);
        $this->assertNotSame('y', $after['two_factor_secret'] ?? null);
        $this->assertSame('ok', $after['name']);
    }

    /* ---------------------------------------------------------------- roles */

    public function test_seeder_is_idempotent_and_keeps_super_only_permissions_off_staff_roles(): void
    {
        $this->seed(AdminAccessSeeder::class);
        $this->seed(AdminAccessSeeder::class);

        $this->assertSame(Permission::count(), Permission::distinct('name')->count('name'));
        foreach (Role::staff()->with('permissions')->get() as $role) {
            $this->assertFalse($role->permissions->contains('is_super_only', true), $role->name);
        }
        $this->assertTrue(Role::where('name', 'regional_supervisor')->value('requires_scope'));
    }

    public function test_staff_never_hold_super_only_permissions(): void
    {
        $staff = $this->staff(['operations_manager']);
        Role::where('name', 'operations_manager')->first()->permissions()->attach(Permission::where('name', 'roles.manage')->value('id'));
        $staff->forgetAdminPermissions();

        $this->assertFalse($staff->fresh()->hasAdminPermission('roles.manage'));
        $this->assertTrue($this->superAdmin()->hasAdminPermission('roles.manage'));
    }

    public function test_regional_scope_limits_what_staff_see(): void
    {
        $supervisor = $this->staff(['regional_supervisor'], [25]);
        $inside = $this->makeUser('teacher', ['wilaya' => 25]);
        $outside = $this->makeUser('teacher', ['wilaya' => 16]);

        $ids = app(StaffScopeService::class)->users(\App\Models\User::query()->where('role', 'teacher'), $supervisor, 'teacher')->pluck('id');
        $this->assertTrue($ids->contains($inside->id));
        $this->assertFalse($ids->contains($outside->id));

        $this->actingAs($supervisor)->get('/control/teachers/' . $inside->id)->assertOk();
        $this->assertSame(404, $this->actingAs($supervisor)->get('/control/teachers/' . $outside->id)->status());
    }

    /* ---------------------------------------------------------------- API login */

    public function test_api_login_asks_super_admin_for_the_two_factor_code(): void
    {
        $this->superAdmin(['email' => 'root2fa@pindofuture.test']);
        $credentials = ['email' => 'root2fa@pindofuture.test', 'password' => 'Secret-Pass-123'];

        $this->postJson('/api/v1/auth/login', $credentials)->assertStatus(422)->assertJsonPath('two_factor_required', true);
        $this->postJson('/api/v1/auth/login', $credentials + ['two_factor_code' => '000000'])->assertStatus(422);

        $code = (new Google2FA)->getCurrentOtp(self::TOTP_SECRET);
        $this->postJson('/api/v1/auth/login', $credentials + ['two_factor_code' => $code])->assertOk();
    }

    public function test_staff_cannot_use_the_mobile_api_login(): void
    {
        $this->staff(['support'], email: 'support@pindofuture.test');

        $this->postJson('/api/v1/auth/login', ['email' => 'support@pindofuture.test', 'password' => 'Secret-Pass-123'])
            ->assertForbidden();
    }

    /* ---------------------------------------------------------------- suspension */

    public function test_suspended_account_is_cut_off_everywhere(): void
    {
        $admin = $this->superAdmin();
        $student = $this->makeUser('student', ['email' => 'frozen@pindofuture.test']);
        $token = $student->createToken('app')->plainTextToken;

        $this->withToken($token)->getJson('/api/v1/auth/me')->assertOk();
        app(UserAdminService::class)->suspend($student, 'مخالفة شروط الاستخدام', $admin);

        $this->app['auth']->forgetGuards();
        $this->withToken($token)->getJson('/api/v1/auth/me')->assertStatus(401);
        $this->postJson('/api/v1/auth/login', ['email' => 'frozen@pindofuture.test', 'password' => 'Secret-Pass-123'])
            ->assertForbidden()->assertJsonPath('account_suspended', true);
        $this->assertDatabaseHas('admin_audit_logs', ['action' => 'user.suspended', 'subject_id' => $student->id]);

        app(UserAdminService::class)->reactivate($student->fresh(), 'تمت تسوية الوضعية', $admin);
        $this->postJson('/api/v1/auth/login', ['email' => 'frozen@pindofuture.test', 'password' => 'Secret-Pass-123'])->assertOk();
    }

    public function test_admin_accounts_cannot_be_suspended_by_staff(): void
    {
        $support = $this->staff(['support']);
        $root = $this->superAdmin();

        $this->expectException(AdminActionException::class);
        app(UserAdminService::class)->suspend($root, 'محاولة غير مسموحة', $support);
    }

    /* ---------------------------------------------------------------- impersonation */

    public function test_impersonation_is_read_only_single_use_and_audited(): void
    {
        $admin = $this->superAdmin();
        $student = $this->makeUser('student');
        $start = app(ImpersonationService::class)->start($student, 'مساعدة التلميذ في مشكلة الدفع', $admin);

        $response = $this->postJson('/api/v1/auth/impersonation/exchange', ['code' => $start['code']])
            ->assertOk()->assertJsonPath('impersonation.read_only', true);
        $token = $response->json('token');

        $this->postJson('/api/v1/auth/impersonation/exchange', ['code' => $start['code']])->assertForbidden();

        $this->app['auth']->forgetGuards();
        $this->withToken($token)->getJson('/api/v1/auth/me')->assertOk()->assertJsonPath('user.id', $student->id);
        $this->withToken($token)->postJson('/api/v1/checkout/charge/1', [])->assertForbidden()->assertJsonPath('impersonation', true);
        $this->withToken($token)->postJson('/api/v1/auth/impersonation/end')->assertOk();

        $this->assertDatabaseHas('admin_audit_logs', ['action' => 'user.impersonation_started', 'subject_id' => $student->id]);
        $this->assertNotNull($start['session']->fresh()->ended_at);
    }

    public function test_admin_accounts_cannot_be_impersonated(): void
    {
        $this->expectException(AdminActionException::class);
        app(ImpersonationService::class)->start($this->staff(['support']), 'سبب طويل بما يكفي هنا', $this->superAdmin());
    }

    /* ---------------------------------------------------------------- LiveKit webhook */

    public function test_livekit_webhook_requires_a_valid_signature_and_updates_the_class(): void
    {
        config(['streaming.livekit.api_key' => 'APItestkey', 'streaming.livekit.api_secret' => str_repeat('s', 40), 'streaming.livekit.url' => 'wss://lk.test']);
        $teacher = $this->makeUser('teacher');
        $session = ClassroomSession::create([
            'session_id' => (string) Str::uuid(), 'user_id' => $teacher->id, 'title' => 'حصة',
            'status' => ClassroomSession::STATUS_ACTIVE, 'scheduled_at' => now(), 'started_at' => now(),
        ]);
        $body = json_encode([
            'id' => 'EV_1', 'event' => 'participant_left', 'createdAt' => time(),
            'room' => ['name' => $session->session_id, 'numParticipants' => 3],
            'participant' => ['identity' => 'student_9', 'sid' => 'PA_1', 'disconnectReason' => 'DUPLICATE_IDENTITY'],
        ]);

        $this->call('POST', '/api/v1/webhooks/livekit', [], [], [], ['CONTENT_TYPE' => 'application/webhook+json', 'HTTP_AUTHORIZATION' => 'bogus'], $body)
            ->assertStatus(401);
        $this->call('POST', '/api/v1/webhooks/livekit', [], [], [], ['CONTENT_TYPE' => 'application/webhook+json', 'HTTP_AUTHORIZATION' => $this->webhookToken($body . 'x')], $body)
            ->assertStatus(401);

        for ($i = 0; $i < 2; $i++) { // LiveKit retries: the second delivery is ignored
            $this->call('POST', '/api/v1/webhooks/livekit', [], [], [], ['CONTENT_TYPE' => 'application/webhook+json', 'HTTP_AUTHORIZATION' => $this->webhookToken($body)], $body)
                ->assertOk();
        }

        $this->assertDatabaseCount('live_events', 1);
        $this->assertSame(3, $session->fresh()->live_participants_count);
        $this->assertSame(1, LiveAlert::open()->where('type', LiveAlert::SHARED_ACCOUNT)->count());
    }

    private function webhookToken(string $body): string
    {
        $b64 = fn ($v) => rtrim(strtr(base64_encode($v), '+/', '-_'), '=');
        $header = $b64(json_encode(['alg' => 'HS256', 'typ' => 'JWT']));
        $payload = $b64(json_encode([
            'iss' => 'APItestkey', 'nbf' => time() - 10, 'exp' => time() + 300,
            'sha256' => base64_encode(hash('sha256', $body, true)),
        ]));

        return "{$header}.{$payload}." . $b64(hash_hmac('sha256', "{$header}.{$payload}", str_repeat('s', 40), true));
    }
}
