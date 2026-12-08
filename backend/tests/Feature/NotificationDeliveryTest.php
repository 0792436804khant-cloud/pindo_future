<?php

namespace Tests\Feature;

use App\Jobs\SendPushNotificationJob;
use App\Models\AppNotification;
use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\DeviceToken;
use App\Models\ParentStudent;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\NotificationService;
use App\Services\Push\FcmPushService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\Bus;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;
use Tests\TestCase;

class NotificationDeliveryTest extends TestCase
{
    use RefreshDatabase;

    private User $teacher;
    private User $student;
    private User $parent;
    private StudyCohort $cohort;

    protected function setUp(): void
    {
        parent::setUp();

        $this->teacher = $this->makeUser(Role::TEACHER, 'الأستاذ مهدي');
        $this->student = $this->makeUser(Role::STUDENT, 'تلميذ');
        $this->parent = $this->makeUser(Role::PARENT, 'ولي');

        $this->cohort = StudyCohort::create([
            'teacher_id' => $this->teacher->id,
            'name' => 'فوج 1',
            'subject' => 'الرياضيات',
            'academic_level' => '3AS',
            'included_sessions_count' => 8,
            'is_active' => true,
        ]);
        CohortMember::create([
            'cohort_id' => $this->cohort->id,
            'student_id' => $this->student->id,
            'status' => 'active',
            'sessions_quota' => 8,
            'sessions_attended' => 0,
            'joined_at' => now(),
        ]);
        ParentStudent::create([
            'parent_id' => $this->parent->id,
            'student_id' => $this->student->id,
            'relationship' => 'father',
            'status' => 'active',
            'linked_at' => now(),
        ]);
    }

    private function makeUser(string $role, string $name): User
    {
        return User::create([
            'name' => $name,
            'email' => 'n.'.Str::random(8).'@example.com',
            'password' => bcrypt('Password123!'),
            'role' => $role,
        ]);
    }

    private function makeSession(Carbon $at, string $status = ClassroomSession::STATUS_SCHEDULED): ClassroomSession
    {
        return ClassroomSession::create([
            'user_id' => $this->teacher->id,
            'cohort_id' => $this->cohort->id,
            'title' => 'المتتاليات',
            'status' => $status,
            'scheduled_at' => $at,
            'settings' => ['duration_minutes' => 90],
        ]);
    }

    private function notice(User $user, ClassroomSession $session, string $type, array $extra = []): AppNotification
    {
        return AppNotification::create([
            'user_id' => $user->id,
            'type' => $type,
            'title' => 'old',
            'body' => 'old',
            'data' => array_merge(['session_id' => $session->session_id], $extra),
        ]);
    }

    public function test_center_returns_arabic_time_and_supports_incremental_polling(): void
    {
        $first = AppNotification::create(['user_id' => $this->student->id, 'type' => 'usage', 'title' => 'a', 'body' => 'a', 'data' => []]);
        $first->forceFill(['created_at' => now()->subDays(2)])->save();
        $second = AppNotification::create(['user_id' => $this->student->id, 'type' => 'usage', 'title' => 'b', 'body' => 'b', 'data' => []]);

        $all = $this->actingAs($this->student)->getJson('/api/v1/notifications')->assertOk();
        $all->assertJsonPath('unread_count', 2)->assertJsonPath('latest_id', $second->id);
        $this->assertStringNotContainsString('ago', $all->json('data.1.time_ago'));
        $this->assertStringContainsString('منذ', $all->json('data.1.time_ago'));

        $this->actingAs($this->student)->getJson("/api/v1/notifications?after_id={$first->id}")
            ->assertOk()
            ->assertJsonCount(1, 'data')
            ->assertJsonPath('data.0.id', $second->id);
    }

    public function test_read_dismiss_and_clear_are_scoped_to_the_owner(): void
    {
        $mine = AppNotification::create(['user_id' => $this->student->id, 'type' => 'usage', 'title' => 'a', 'body' => 'a', 'data' => []]);
        $other = AppNotification::create(['user_id' => $this->parent->id, 'type' => 'usage', 'title' => 'b', 'body' => 'b', 'data' => []]);

        $this->actingAs($this->student)->postJson("/api/v1/notifications/{$mine->id}/read")
            ->assertOk()->assertJsonPath('unread_count', 0);

        $this->actingAs($this->student)->deleteJson("/api/v1/notifications/{$other->id}")->assertNotFound();
        $this->assertDatabaseHas('app_notifications', ['id' => $other->id]);

        $this->actingAs($this->student)->deleteJson('/api/v1/notifications/read')->assertOk()->assertJsonPath('deleted_count', 1);
        $this->assertDatabaseMissing('app_notifications', ['id' => $mine->id]);
    }

    public function test_rescheduling_replaces_old_notices_and_tells_students_and_parents_the_new_local_time(): void
    {
        $session = $this->makeSession(now()->addDays(3)->setTime(17, 0));
        $this->notice($this->student, $session, AppNotification::TYPE_LIVE_SESSION_STARTING, ['reminder_window' => 'pre_24h']);
        $this->notice($this->parent, $session, AppNotification::TYPE_GUARDIAN_ALERT, ['reminder_window' => 'pre_24h']);

        // 10:00 UTC = 11:00 in Algiers (UTC+1, no DST).
        $newUtc = now()->addDays(5)->setTime(10, 0)->utc();
        $this->actingAs($this->teacher)
            ->putJson("/api/v1/teacher/sessions/{$session->session_id}", ['scheduled_at' => $newUtc->format('Y-m-d\TH:i:s\Z')])
            ->assertOk();

        $this->assertSame(0, AppNotification::where('title', 'old')->count(), 'outdated reminders must disappear');

        $studentNotice = AppNotification::where('user_id', $this->student->id)->sole();
        $this->assertSame(AppNotification::TYPE_SESSION_RESCHEDULED, $studentNotice->type);
        $this->assertStringContainsString($newUtc->copy()->timezone('Africa/Algiers')->format('Y-m-d').' 11:00', $studentNotice->body);

        $this->assertSame(1, AppNotification::where('user_id', $this->parent->id)->where('type', AppNotification::TYPE_SESSION_RESCHEDULED)->count());
    }

    public function test_title_only_edit_does_not_spam_a_notification(): void
    {
        $session = $this->makeSession(now()->addDays(3));

        $this->actingAs($this->teacher)
            ->putJson("/api/v1/teacher/sessions/{$session->session_id}", ['title' => 'عنوان جديد'])
            ->assertOk();

        $this->assertSame(0, AppNotification::where('user_id', $this->student->id)->count());
    }

    public function test_deleting_a_session_retires_its_notices_and_announces_the_cancellation(): void
    {
        $session = $this->makeSession(now()->addDays(2));
        $this->notice($this->student, $session, AppNotification::TYPE_LIVE_SESSION_STARTING);

        $this->actingAs($this->teacher)->deleteJson("/api/v1/teacher/sessions/{$session->session_id}")->assertOk();

        $this->assertSame(0, AppNotification::where('title', 'old')->count());
        $this->assertSame(AppNotification::TYPE_SESSION_CANCELLED, AppNotification::where('user_id', $this->student->id)->sole()->type);
        $this->assertSame(AppNotification::TYPE_SESSION_CANCELLED, AppNotification::where('user_id', $this->parent->id)->sole()->type);
    }

    public function test_live_alert_disappears_when_the_session_ends(): void
    {
        $session = $this->makeSession(now()->subMinutes(10), ClassroomSession::STATUS_ACTIVE);
        $this->notice($this->student, $session, AppNotification::TYPE_LIVE_SESSION_STARTED, ['is_live' => true]);
        $unrelated = AppNotification::create(['user_id' => $this->student->id, 'type' => 'payment_confirmed', 'title' => 'pay', 'body' => 'pay', 'data' => ['session_id' => $session->session_id]]);

        $session->end();

        $this->assertSame(0, AppNotification::where('type', AppNotification::TYPE_LIVE_SESSION_STARTED)->count());
        $this->assertDatabaseHas('app_notifications', ['id' => $unrelated->id]);
    }

    public function test_prune_removes_notices_of_sessions_whose_slot_passed_and_keeps_upcoming_ones(): void
    {
        $missed = $this->makeSession(now()->subHours(5));
        $upcoming = $this->makeSession(now()->addHours(5));
        $this->notice($this->student, $missed, AppNotification::TYPE_LIVE_SESSION_STARTING);
        $keep = $this->notice($this->student, $upcoming, AppNotification::TYPE_LIVE_SESSION_STARTING);

        $retired = app(NotificationService::class)->pruneObsoleteSessionNotifications();

        $this->assertSame(1, $retired);
        $this->assertSame([$keep->id], AppNotification::pluck('id')->all());
    }

    public function test_reminders_show_algiers_time_and_are_resent_after_a_reschedule(): void
    {
        Carbon::setTestNow(Carbon::parse('2026-12-10 08:00:00', 'UTC'));
        $session = $this->makeSession(Carbon::parse('2026-12-10 18:00:00', 'UTC'));
        $service = app(NotificationService::class);

        $service->dispatchUpcomingSessionReminders();
        $first = AppNotification::where('user_id', $this->student->id)->sole();
        $this->assertStringContainsString('2026-12-10 19:00', $first->body, 'reminder must use Algiers time');

        // Running the loop again sends nothing new.
        $this->assertSame(0, $service->dispatchUpcomingSessionReminders());

        $session->update(['scheduled_at' => Carbon::parse('2026-12-10 20:00:00', 'UTC')]);
        $service->notifySessionRescheduled($session->fresh(), $this->teacher->name);

        $reminder = AppNotification::where('user_id', $this->student->id)->whereNotNull('data->reminder_window')->sole();
        $this->assertStringContainsString('2026-12-10 21:00', $reminder->body);

        Carbon::setTestNow();
    }

    public function test_device_tokens_register_move_between_accounts_and_unregister(): void
    {
        $token = str_repeat('a', 40);

        $this->actingAs($this->student)->postJson('/api/v1/devices', ['token' => $token, 'platform' => 'android'])
            ->assertCreated()->assertJsonPath('push_enabled', false);
        $this->actingAs($this->parent)->postJson('/api/v1/devices', ['token' => $token])->assertCreated();

        $this->assertSame($this->parent->id, DeviceToken::where('token', $token)->sole()->user_id);

        $this->actingAs($this->parent)->deleteJson('/api/v1/devices', ['token' => $token])->assertOk();
        $this->assertSame(0, DeviceToken::count());

        $this->actingAs($this->student)->postJson('/api/v1/devices', ['token' => 'short'])->assertStatus(422);

        // The app unregisters with POST (its HTTP client sends no body on DELETE); only the owner can remove it.
        $this->actingAs($this->student)->postJson('/api/v1/devices', ['token' => $token])->assertCreated();
        $this->actingAs($this->parent)->postJson('/api/v1/devices/unregister', ['token' => $token])->assertOk();
        $this->assertSame(1, DeviceToken::count());
        $this->actingAs($this->student)->postJson('/api/v1/devices/unregister', ['token' => $token])->assertOk();
        $this->assertSame(0, DeviceToken::count());
    }

    public function test_browser_notification_click_with_closed_tab_opens_the_web_app(): void
    {
        $this->get('/?notification_id=42&notification_payload=%7B%7D&evil=1')
            ->assertRedirect('/app/?notification_id=42&notification_payload=%7B%7D');

        $this->get('/')->assertOk();
    }

    public function test_no_push_job_is_queued_when_firebase_is_not_configured(): void
    {
        Bus::fake();
        AppNotification::create(['user_id' => $this->student->id, 'type' => 'usage', 'title' => 'a', 'body' => 'a', 'data' => []]);
        Bus::assertNotDispatched(SendPushNotificationJob::class);
    }

    public function test_live_alert_is_pushed_on_the_loud_channel_and_dead_tokens_are_removed(): void
    {
        $this->configureFakeFirebase();
        DeviceToken::create(['user_id' => $this->student->id, 'token' => 'good-token-'.str_repeat('x', 20), 'platform' => 'android']);
        DeviceToken::create(['user_id' => $this->student->id, 'token' => 'dead-token-'.str_repeat('y', 20), 'platform' => 'android']);

        Http::fake([
            'oauth2.googleapis.com/*' => Http::response(['access_token' => 'ya29.test', 'expires_in' => 3600]),
            'fcm.googleapis.com/*' => function ($request) {
                if (str_starts_with($request['message']['token'], 'dead-token')) {
                    return Http::response(['error' => ['status' => 'NOT_FOUND', 'details' => [['errorCode' => 'UNREGISTERED']]]], 404);
                }

                return Http::response(['name' => 'projects/p/messages/1']);
            },
        ]);

        $session = $this->makeSession(now(), ClassroomSession::STATUS_ACTIVE);
        $sent = app(NotificationService::class)->notifySessionLive($session);
        $this->assertGreaterThan(0, $sent);

        Http::assertSent(function ($request) {
            if (! str_contains($request->url(), 'fcm.googleapis.com') || ! str_starts_with($request['message']['token'], 'good-token')) {
                return false;
            }
            $android = $request['message']['android'];

            return $request->hasHeader('Authorization', 'Bearer ya29.test')
                && $android['priority'] === 'HIGH'
                && $android['notification']['channel_id'] === 'pindo_live'
                && $android['notification']['sound'] === 'live_alert'
                && $request['message']['data']['session_id'] !== '';
        });

        $this->assertSame(['good-token-'.str_repeat('x', 20)], DeviceToken::pluck('token')->all());
    }

    public function test_service_account_jwt_is_signed_with_the_private_key(): void
    {
        $this->configureFakeFirebase();
        DeviceToken::create(['user_id' => $this->student->id, 'token' => 'tok-'.str_repeat('z', 30), 'platform' => 'android']);
        Http::fake([
            'oauth2.googleapis.com/*' => Http::response(['access_token' => 'ya29.x', 'expires_in' => 3600]),
            'fcm.googleapis.com/*' => Http::response(['name' => 'ok']),
        ]);

        app(FcmPushService::class)->sendToUsers([$this->student->id], 't', 'b', 'usage');

        Http::assertSent(function ($request) {
            if (! str_contains($request->url(), 'oauth2.googleapis.com')) {
                return false;
            }
            [$header, $claims, $signature] = explode('.', $request['assertion']);
            $publicKey = openssl_pkey_get_details(openssl_pkey_get_private(config('test.fcm_private_key')))['key'];
            $valid = openssl_verify("{$header}.{$claims}", base64_decode(strtr($signature, '-_', '+/')), $publicKey, OPENSSL_ALGO_SHA256);
            $payload = json_decode(base64_decode(strtr($claims, '-_', '+/')), true);

            return $valid === 1 && $payload['scope'] === 'https://www.googleapis.com/auth/firebase.messaging';
        });
    }

    private function configureFakeFirebase(): void
    {
        // Throwaway RSA key generated only for these tests (not linked to any Firebase project).
        $pem = file_get_contents(base_path('tests/Fixtures/fcm-test-service-account.key'));
        config([
            'test.fcm_private_key' => $pem,
            'notifications.fcm.credentials' => base64_encode(json_encode([
                'type' => 'service_account',
                'project_id' => 'pindo-test',
                'client_email' => 'push@pindo-test.iam.gserviceaccount.com',
                'private_key' => $pem,
                'token_uri' => 'https://oauth2.googleapis.com/token',
            ])),
        ]);
        $this->app->forgetInstance(FcmPushService::class);
    }
}
