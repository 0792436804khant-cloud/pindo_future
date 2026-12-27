<?php

namespace Tests\Feature;

use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\Order;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Tests\TestCase;

class LiveWindowChatAndAdminReceiptsTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();

        Role::firstOrCreate(['name' => Role::ADMIN], ['label' => 'Administrator']);
        Role::firstOrCreate(['name' => Role::TEACHER], ['label' => 'Teacher']);
        Role::firstOrCreate(['name' => Role::STUDENT], ['label' => 'Student']);
    }

    private function makeUser(string $role, string $name = 'User'): User
    {
        $slug = Str::random(8);

        return User::create([
            'name' => $name,
            'email' => "user.{$slug}@example.com",
            'password' => bcrypt('Password123!'),
            'role' => $role,
        ]);
    }

    public function test_teacher_and_student_chats_hub_lists_cohorts_and_persists_media(): void
    {
        Storage::fake('public');

        $teacher = $this->makeUser(Role::TEACHER, 'الأستاذ مهدي');
        $student = $this->makeUser(Role::STUDENT, 'ياسين التلميذ');

        $cohort = StudyCohort::create([
            'teacher_id' => $teacher->id,
            'name' => 'فوج 1',
            'subject' => 'الفيزياء',
            'academic_level' => 'ثالثة ثانوي (BAC)',
            'bundle_price' => 3500,
        ]);

        CohortMember::create([
            'cohort_id' => $cohort->id,
            'student_id' => $student->id,
            'status' => 'active',
            'joined_at' => now(),
        ]);

        // Hub lists cohort even before any messages are posted
        $this->actingAs($teacher, 'sanctum')
            ->getJson('/api/v1/cohorts/chats')
            ->assertOk()
            ->assertJsonCount(1, 'data.rooms')
            ->assertJsonPath('data.rooms.0.cohort_name', 'فوج 1')
            ->assertJsonPath('data.rooms.0.unread_count', 0);

        // Teacher uploads an image in cohort chat -> permanently stored in DB + Storage
        $img = UploadedFile::fake()->image('board_summary.jpg', 120, 120);
        $msgRes = $this->actingAs($teacher, 'sanctum')
            ->post('/api/v1/cohorts/' . $cohort->id . '/chat/messages', [
                'text' => 'ملخص السبورة اليوم',
                'message_type' => 'image',
                'image' => $img,
            ], ['Accept' => 'application/json']);

        $msgRes->assertStatus(201);
        $imageUrl = $msgRes->json('data.image_url');
        $this->assertNotEmpty($imageUrl);
        $this->assertStringStartsWith('/storage/chat_media/', $imageUrl);
        Storage::disk('public')->assertExists(str_replace('/storage/', '', $imageUrl));

        // Student sees unread_count = 1 in Hub before opening chat
        $this->actingAs($student, 'sanctum')
            ->getJson('/api/v1/cohorts/chats')
            ->assertOk()
            ->assertJsonPath('data.total_unread', 1)
            ->assertJsonPath('data.rooms.0.unread_count', 1)
            ->assertJsonPath('data.rooms.0.last_message_text', 'ملخص السبورة اليوم');

        // Student opens chat room -> message persists & becomes read
        $this->actingAs($student, 'sanctum')
            ->getJson("/api/v1/cohorts/{$cohort->id}/chat/messages")
            ->assertOk()
            ->assertJsonCount(1, 'data.messages')
            ->assertJsonPath('data.messages.0.image_url', $imageUrl);

        $this->actingAs($student, 'sanctum')
            ->getJson('/api/v1/cohorts/chats')
            ->assertOk()
            ->assertJsonPath('data.total_unread', 0);
    }

    public function test_live_session_blocks_early_start_and_enforces_student_quota_and_window(): void
    {
        $teacher = $this->makeUser(Role::TEACHER, 'الأستاذ مهدي');
        $studentWithQuota = $this->makeUser(Role::STUDENT, 'تلميذ برصيد');
        $studentExhausted = $this->makeUser(Role::STUDENT, 'تلميذ منتهي الرصيد');

        $cohort = StudyCohort::create([
            'teacher_id' => $teacher->id,
            'name' => 'فوج الفيزياء',
            'subject' => 'الفيزياء',
            'academic_level' => 'ثالثة ثانوي (BAC)',
            'included_sessions_count' => 8,
            'bundle_price' => 3500,
        ]);

        CohortMember::create([
            'cohort_id' => $cohort->id,
            'student_id' => $studentWithQuota->id,
            'status' => 'active',
            'live_access' => true,
            'sessions_quota' => 8,
            'sessions_attended' => 2,
            'joined_at' => now(),
        ]);

        CohortMember::create([
            'cohort_id' => $cohort->id,
            'student_id' => $studentExhausted->id,
            'status' => 'active',
            'live_access' => true,
            'sessions_quota' => 8,
            'sessions_attended' => 8,
            'joined_at' => now(),
        ]);

        // Future session tomorrow marked active erroneously -> teacher cannot start/join & dashboard auto-heals it
        $tomorrowSession = ClassroomSession::create([
            'user_id' => $teacher->id,
            'cohort_id' => $cohort->id,
            'title' => 'درس 5 غداً',
            'status' => ClassroomSession::STATUS_ACTIVE,
            'scheduled_at' => now()->addDay(),
        ]);

        $this->actingAs($teacher, 'sanctum')
            ->postJson("/api/v1/teacher/sessions/{$tomorrowSession->session_id}/start")
            ->assertStatus(422)
            ->assertJsonPath('window_state', 'too_early');

        $this->actingAs($teacher, 'sanctum')
            ->postJson("/api/v1/sessions/{$tomorrowSession->session_id}/token")
            ->assertStatus(422)
            ->assertJsonPath('window_state', 'too_early');

        $dash = $this->actingAs($teacher, 'sanctum')
            ->getJson('/api/v1/teacher/dashboard')
            ->assertOk();
        $dash->assertJsonPath('data.stats.scheduled_sessions_count', 1)
            ->assertJsonPath('data.upcoming_session.is_live', false);
        $this->assertEquals(ClassroomSession::STATUS_SCHEDULED, $tomorrowSession->fresh()->status);

        // Session starting right now -> teacher CAN start, valid student CAN join, exhausted student BLOCKED
        $nowSession = ClassroomSession::create([
            'user_id' => $teacher->id,
            'cohort_id' => $cohort->id,
            'title' => 'درس مباشر الآن',
            'status' => ClassroomSession::STATUS_SCHEDULED,
            'scheduled_at' => now()->addMinutes(5),
        ]);

        $this->actingAs($teacher, 'sanctum')
            ->postJson("/api/v1/teacher/sessions/{$nowSession->session_id}/start")
            ->assertOk()
            ->assertJsonPath('session.is_live', true);

        $this->actingAs($studentWithQuota, 'sanctum')
            ->postJson("/api/v1/sessions/{$nowSession->session_id}/token")
            ->assertOk()
            ->assertJsonPath('participant.role', 'student');

        $this->actingAs($studentExhausted, 'sanctum')
            ->postJson("/api/v1/sessions/{$nowSession->session_id}/token")
            ->assertStatus(403)
            ->assertJsonPath('requires_renewal', true);
    }

    public function test_admin_exclusively_reviews_and_approves_payment_receipts(): void
    {
        $admin = $this->makeUser(Role::ADMIN, 'الإدارة');
        $teacher = $this->makeUser(Role::TEACHER, 'الأستاذ مهدي');
        $student = $this->makeUser(Role::STUDENT, 'مريم التلميذة');

        $cohort = StudyCohort::create([
            'teacher_id' => $teacher->id,
            'name' => 'فوج النخبة',
            'subject' => 'الرياضيات',
            'academic_level' => 'ثالثة ثانوي (BAC)',
            'live_sessions_price' => 2500,
            'library_price' => 1500,
            'bundle_price' => 3500,
            'include_library' => true,
            'included_sessions_count' => 8,
        ]);

        $order = Order::create([
            'user_id' => $student->id,
            'cohort_id' => $cohort->id,
            'package_type' => StudyCohort::PACKAGE_FULL_BUNDLE,
            'amount' => 3500,
            'currency' => 'DZD',
            'status' => Order::STATUS_PENDING,
            'payment_method' => 'BaridiMob',
            'receipt_image_path' => 'receipts/sample.jpg',
        ]);

        CohortMember::create([
            'cohort_id' => $cohort->id,
            'student_id' => $student->id,
            'status' => 'pending',
            'live_access' => false,
            'library_access' => false,
        ]);

        // Teacher cannot approve receipts via admin endpoint
        $this->actingAs($teacher, 'sanctum')
            ->postJson("/api/v1/admin/receipts/{$order->id}/approve")
            ->assertStatus(403);

        // Admin sees pending receipt and approves it
        $this->actingAs($admin, 'sanctum')
            ->getJson('/api/v1/admin/dashboard')
            ->assertOk()
            ->assertJsonPath('data.kpis.pending_receipts_count', 1);

        $this->actingAs($admin, 'sanctum')
            ->postJson("/api/v1/admin/receipts/{$order->id}/approve", ['received_amount' => 3500])
            ->assertOk();

        $this->assertDatabaseHas('orders', [
            'id' => $order->id,
            'status' => Order::STATUS_COMPLETED,
        ]);

        $this->assertDatabaseHas('cohort_members', [
            'cohort_id' => $cohort->id,
            'student_id' => $student->id,
            'status' => 'active',
            'live_access' => 1,
            'library_access' => 1,
            'sessions_quota' => 8,
        ]);
    }

    public function test_expired_sessions_never_appear_as_upcoming_for_teacher_or_student(): void
    {
        $teacher = User::create([
            'name' => 'أ. مهدي زنير',
            'email' => 'mehdi.exp@example.com',
            'password' => bcrypt('Password123!'),
            'role' => Role::TEACHER,
            'teacher_id' => 'TCH_EXP_01',
        ]);
        $student = $this->makeUser(Role::STUDENT, 'تلميذ تجربة الانتهاء');

        $cohort = StudyCohort::create([
            'teacher_id' => $teacher->id,
            'name' => 'فوج 1',
            'subject' => 'Physics & Chemistry',
            'academic_level' => 'ثالثة ثانوي (BAC)',
            'bundle_price' => 3500,
            'is_active' => true,
        ]);

        CohortMember::create([
            'cohort_id' => $cohort->id,
            'student_id' => $student->id,
            'status' => 'active',
            'live_access' => true,
            'library_access' => true,
            'sessions_quota' => 16,
            'sessions_attended' => 0,
            'joined_at' => now()->subDays(3),
        ]);

        // Reproduce stale active session from 2 days ago + expired unstarted scheduled session from today
        $staleActive = ClassroomSession::create([
            'user_id' => $teacher->id,
            'cohort_id' => $cohort->id,
            'title' => 'درس 5',
            'status' => ClassroomSession::STATUS_ACTIVE,
            'scheduled_at' => now()->subDays(2),
            'started_at' => now()->subDays(2),
            'settings' => ['duration_minutes' => 120],
        ]);

        $missedEarlierToday = ClassroomSession::create([
            'user_id' => $teacher->id,
            'cohort_id' => $cohort->id,
            'title' => 'حصة الصباح الفائتة',
            'status' => ClassroomSession::STATUS_SCHEDULED,
            'scheduled_at' => now()->subHours(4),
            'settings' => ['duration_minutes' => 60],
        ]);

        // Teacher dashboard must heal stale active session and exclude both expired sessions
        $teacherDash = $this->actingAs($teacher, 'sanctum')
            ->getJson('/api/v1/teacher/dashboard')
            ->assertOk();

        $teacherDash->assertJsonPath('data.upcoming_session', null);
        $teacherDash->assertJsonPath('data.stats.scheduled_sessions_count', 0);
        $this->assertEmpty($teacherDash->json('data.today_schedule'));

        $this->assertEquals(ClassroomSession::STATUS_ENDED, $staleActive->fresh()->status);

        // Student dashboard must NOT show expired session as upcoming, while still keeping enrolled cohort
        $studentDash = $this->actingAs($student, 'sanctum')
            ->getJson('/api/v1/student/dashboard')
            ->assertOk();

        $studentDash->assertJsonPath('data.next_session', null);
        $this->assertEmpty($studentDash->json('data.today_schedule'));
        $studentDash->assertJsonCount(1, 'data.enrolled_cohorts');
        $studentDash->assertJsonPath('data.enrolled_cohorts.0.cohort_id', $cohort->id);
        $studentDash->assertJsonPath('data.enrolled_cohorts.0.next_session', null);

        // Preview, my cohorts, and public teacher profile also exclude expired sessions
        $this->actingAs($student, 'sanctum')
            ->getJson('/api/v1/student/cohorts')
            ->assertOk()
            ->assertJsonCount(0, 'data.0.sessions');

        $this->getJson("/api/v1/cohorts/{$cohort->id}/preview")
            ->assertOk()
            ->assertJsonCount(0, 'data.cohort.upcoming_sessions_preview');

        $teacherCode = $teacher->fresh()->teacher_id ?? 'TCH_EXP_01';
        $this->getJson("/api/v1/teachers/{$teacherCode}/public")
            ->assertOk()
            ->assertJsonPath('data.active_session', null)
            ->assertJsonCount(0, 'data.upcoming_sessions');
    }
}
