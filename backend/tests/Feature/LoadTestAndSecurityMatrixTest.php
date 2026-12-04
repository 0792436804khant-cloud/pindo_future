<?php

namespace Tests\Feature;

use App\Http\Controllers\Api\Student\CohortLibraryController;
use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\CreditLedger;
use App\Models\GuardianNote;
use App\Models\ParentStudent;
use App\Models\Role;
use App\Models\SessionRecording;
use App\Models\StudyCohort;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Tests\TestCase;

class LoadTestAndSecurityMatrixTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed();
    }

    public function test_full_security_and_minor_privacy_authorization_matrix(): void
    {
        Storage::fake('public');

        $teacherA = User::where('email', 'teacher.demo@pindofuture.com')->firstOrFail();
        $teacherRole = Role::firstOrCreate(['name' => Role::TEACHER], ['label' => 'Teacher']);
        $studentRole = Role::firstOrCreate(['name' => Role::STUDENT], ['label' => 'Student']);
        $parentRole = Role::firstOrCreate(['name' => Role::PARENT], ['label' => 'Parent']);

        $teacherB = User::create([
            'name' => 'أستاذ منافس',
            'email' => 'teacher.b@sec.local',
            'password' => bcrypt('Secret#123'),
            'role' => Role::TEACHER,
            'teacher_id' => 'TEA-SEC-B',
        ]);
        $teacherB->roles()->attach($teacherRole);

        $studentA = User::where('email', 'student.demo@pindofuture.com')->firstOrFail();
        $studentB = User::create([
            'name' => 'تلميذ غريب',
            'email' => 'stranger.student@sec.local',
            'password' => bcrypt('Secret#123'),
            'role' => Role::STUDENT,
            'student_id' => 'STU-SEC-B',
        ]);
        $studentB->roles()->attach($studentRole);

        $parentA = User::where('email', 'parent.demo@pindofuture.com')->firstOrFail();
        $parentB = User::create([
            'name' => 'ولي أمر آخر',
            'email' => 'parent.b@sec.local',
            'password' => bcrypt('Secret#123'),
            'role' => Role::PARENT,
        ]);
        $parentB->roles()->attach($parentRole);

        // Link parentA <-> studentA, and parentB <-> studentB
        ParentStudent::firstOrCreate(
            ['parent_id' => $parentA->id, 'student_id' => $studentA->id],
            ['relationship' => 'Guardian', 'status' => 'active', 'linked_at' => now()]
        );
        ParentStudent::firstOrCreate(
            ['parent_id' => $parentB->id, 'student_id' => $studentB->id],
            ['relationship' => 'Guardian', 'status' => 'active', 'linked_at' => now()]
        );

        $noteForStudentA = GuardianNote::create([
            'student_id' => $studentA->id,
            'parent_id' => $parentA->id,
            'author_id' => $teacherA->id,
            'title' => 'ملاحظة خاصة بالتلميذ A',
            'content' => 'تقرير مواظبة سري',
            'type' => 'progress_report',
            'is_acknowledged' => false,
        ]);

        // Create Cohort + Live Session + Protected Recording owned by Teacher A (only Student A enrolled)
        $cohortA = StudyCohort::create([
            'cohort_code' => 'COH-SEC-A',
            'teacher_id' => $teacherA->id,
            'name' => 'فوج النخبة المحمي',
            'subject' => 'الرياضيات',
            'academic_level' => '3AS',
            'stream' => 'علوم تجريبية',
            'max_students' => 50,
            'monthly_price' => 3000,
            'is_active' => true,
        ]);

        CohortMember::create([
            'cohort_id' => $cohortA->id,
            'student_id' => $studentA->id,
            'status' => 'active',
            'live_access' => true,
            'library_access' => true,
            'sessions_quota' => 8,
            'joined_at' => now(),
        ]);

        $sessionA = ClassroomSession::create([
            'session_id' => 'SES_SEC_COH_A',
            'user_id' => $teacherA->id,
            'cohort_id' => $cohortA->id,
            'title' => 'حصة مغلقة خاصة بالفوج',
            'status' => ClassroomSession::STATUS_ACTIVE,
            'scheduled_at' => now(),
            'started_at' => now(),
        ]);

        Storage::disk('public')->put('recordings/sec_test.mp4', 'FAKE_MP4_DATA');
        $recordingA = SessionRecording::create([
            'recording_code' => 'REC_SEC_ONLY',
            'classroom_session_id' => $sessionA->id,
            'cohort_id' => $cohortA->id,
            'teacher_id' => $teacherA->id,
            'title' => 'تسجيل محمي للفوج A',
            'video_storage_path' => 'recordings/sec_test.mp4',
            'storage_disk' => 'public',
            'is_published' => true,
        ]);

        // 1. Parent B IDOR check: cannot view Student A's academics/attendance/schedule/notes or acknowledge A's note
        $this->actingAs($parentB)->getJson("/api/v1/parent/children/{$studentA->id}/academics")->assertStatus(403);
        $this->actingAs($parentB)->getJson("/api/v1/parent/children/{$studentA->id}/attendance")->assertStatus(403);
        $this->actingAs($parentB)->getJson("/api/v1/parent/children/{$studentA->id}/schedule")->assertStatus(403);
        $this->actingAs($parentB)->getJson("/api/v1/parent/children/{$studentA->id}/notes")->assertStatus(403);
        $this->actingAs($parentB)->putJson("/api/v1/parent/notes/{$noteForStudentA->id}/acknowledge")->assertStatus(403);

        // Parent A accesses own child cleanly
        $this->actingAs($parentA)->getJson("/api/v1/parent/children/{$studentA->id}/academics")->assertStatus(200);

        // 2. Un-enrolled Stranger Student B cannot join Live Session, cannot read/post Live Session Chat, cannot access Cohort Chat or Recording
        $this->actingAs($studentB)->postJson("/api/v1/sessions/{$sessionA->session_id}/token")->assertStatus(403);
        $this->actingAs($studentB)->getJson("/api/v1/sessions/{$sessionA->session_id}/messages")->assertStatus(403);
        $this->actingAs($studentB)->postJson("/api/v1/sessions/{$sessionA->session_id}/messages", [
            'message' => 'محاولة اختراق غرفة القاصرين!',
        ])->assertStatus(403);
        $this->actingAs($studentB)->getJson("/api/v1/cohorts/{$cohortA->id}/chat/messages")->assertStatus(403);
        $this->actingAs($studentB)->postJson("/api/v1/cohorts/{$cohortA->id}/chat/messages", ['text' => 'Spam!'])->assertStatus(403);
        $this->actingAs($studentB)->getJson("/api/v1/student/recordings/{$recordingA->id}/stream")->assertStatus(403);

        // Enrolled Student A enters session, reads & posts chat safely
        $this->actingAs($studentA)->postJson("/api/v1/sessions/{$sessionA->session_id}/token")->assertStatus(200);
        $this->actingAs($studentA)->postJson("/api/v1/sessions/{$sessionA->session_id}/messages", [
            'message' => 'مرحبا أستاذ ✋',
        ])->assertStatus(201);

        // 3. Student A cannot overwrite Instructor's whiteboard
        $this->actingAs($studentA)->postJson("/api/v1/sessions/{$sessionA->session_id}/whiteboard/snapshots", [
            'vector_data' => [['id' => 'hacked']],
        ])->assertStatus(403);

        // 4. Signed recording URL protection: tampered HMAC or unsubscribed UID rejected with 403
        $signedUrl = CohortLibraryController::buildSignedRecordingUrl($recordingA, $studentA->id, 2);
        $parsed = parse_url($signedUrl);
        $this->get($parsed['path'] . '?uid=' . $studentB->id . '&expires=' . (now()->timestamp + 600) . '&sig=tampered')
            ->assertStatus(403);
        $this->get($parsed['path'] . '?' . $parsed['query'])->assertStatus(200);

        // 5. Teacher B isolation: cannot read/update/delete Cohort A or Session A or Recording A
        $this->actingAs($teacherB)->getJson("/api/v1/teacher/cohorts/{$cohortA->id}")->assertStatus(404);
        $this->actingAs($teacherB)->putJson("/api/v1/teacher/sessions/{$sessionA->session_id}", ['title' => 'Hijack'])->assertStatus(404);
        $this->actingAs($teacherB)->deleteJson("/api/v1/teacher/recordings/{$recordingA->id}")->assertStatus(404);

        // 6. Safety report submission for minor protection
        $this->actingAs($studentA)->postJson('/api/v1/compliance/report', [
            'reported_user_id' => $studentB->id,
            'reason' => 'harassment',
            'details' => 'محاولة تواصل مشبوهة',
        ])->assertStatus(201);
    }

    public function test_seed_loadtest_and_cleanup_commands_and_admin_telemetry(): void
    {
        $realCountBefore = User::count();

        $this->artisan('pindo:seed-loadtest', [
            '--students' => 25,
            '--parents' => 12,
            '--teachers' => 5,
            '--cohorts' => 10,
            '--months' => 1,
            '--storm-size' => 15,
            '--tokens' => 15,
        ])->assertExitCode(0);

        $this->assertEquals(25, User::where('email', 'like', 'stu_%@loadtest.local')->count());
        $this->assertEquals(12, User::where('email', 'like', 'par_%@loadtest.local')->count());
        $this->assertEquals(25, DB::table('parent_student')
            ->whereIn('student_id', User::where('email', 'like', 'stu_%@loadtest.local')->pluck('id'))
            ->count());
        $this->assertDatabaseHas('classroom_sessions', ['session_id' => 'LOADTEST_SES_1800']);

        // Admin telemetry check (monitoring readiness)
        $admin = User::where('role', Role::ADMIN)->firstOrFail();
        $student = User::where('role', Role::STUDENT)->firstOrFail();

        $this->actingAs($student)->getJson('/api/v1/admin/telemetry')->assertStatus(403);
        $this->actingAs($admin)->getJson('/api/v1/admin/telemetry')
            ->assertStatus(200)
            ->assertJsonPath('status', 'success')
            ->assertJsonPath('database.connected', true)
            ->assertJsonPath('cache.healthy', true);

        // Cleanup removes all @loadtest.local without harming real accounts
        $this->artisan('pindo:cleanup-loadtest', ['--force' => true])->assertExitCode(0);

        $this->assertEquals(0, User::where('email', 'like', '%@loadtest.local')->count());
        $this->assertDatabaseMissing('classroom_sessions', ['session_id' => 'LOADTEST_SES_1800']);
        $this->assertEquals($realCountBefore, User::count());
    }

    public function test_join_storm_rate_limits_and_atomic_credit_lock(): void
    {
        $teacher = User::where('email', 'teacher.demo@pindofuture.com')->firstOrFail();
        $studentRole = Role::firstOrCreate(['name' => Role::STUDENT], ['label' => 'Student']);

        $cohort = StudyCohort::create([
            'cohort_code' => 'COH-STORM-1',
            'teacher_id' => $teacher->id,
            'name' => 'فوج عاصفة 18:00',
            'subject' => 'الرياضيات',
            'academic_level' => '3AS',
            'stream' => 'علوم تجريبية',
            'max_students' => 500,
            'monthly_price' => 2500,
            'is_active' => true,
        ]);

        $session = ClassroomSession::create([
            'user_id' => $teacher->id,
            'cohort_id' => $cohort->id,
            'session_id' => 'SES_STORM_LOCK_1',
            'title' => 'مراجعة البكالوريا',
            'room_name' => 'pindo-room-storm-lock',
            'status' => ClassroomSession::STATUS_ACTIVE,
            'scheduled_at' => now()->subMinute(),
            'started_at' => now()->subMinute(),
            'duration_minutes' => 120,
        ]);

        // 1. Atomic credit deduction: multiple rapid /token retries deduct credit only ONCE
        $creditStudent = User::create([
            'name' => 'تلميذ رصيد',
            'email' => 'credit.storm@sec.local',
            'password' => bcrypt('Secret#123'),
            'role' => Role::STUDENT,
            'student_id' => 'PINDO-CRED-1',
        ]);
        $creditStudent->roles()->attach($studentRole);

        CreditLedger::create([
            'student_id' => $creditStudent->id,
            'type' => 'purchase',
            'credits_amount' => 2,
            'balance_after' => 2,
            'notes' => 'Initial test pack',
        ]);

        for ($attempt = 0; $attempt < 5; $attempt++) {
            $this->actingAs($creditStudent)
                ->postJson("/api/v1/sessions/{$session->session_id}/token")
                ->assertStatus(200);
        }

        $this->assertEquals(
            1,
            CreditLedger::where('student_id', $creditStudent->id)
                ->where('classroom_session_id', $session->id)
                ->where('type', 'usage')
                ->count()
        );
        $this->assertEquals(1, CreditLedger::getStudentBalance($creditStudent->id));

        // 2. Shared NAT/school IP handles 65 distinct enrolled students cleanly (> old 60/min IP bucket)
        for ($i = 1; $i <= 65; $i++) {
            $stu = User::create([
                'name' => "تلميذ عاصفة {$i}",
                'email' => "storm.stu.{$i}@sec.local",
                'password' => bcrypt('Secret#123'),
                'role' => Role::STUDENT,
                'student_id' => "PINDO-STM-{$i}",
            ]);
            CohortMember::create([
                'cohort_id' => $cohort->id,
                'student_id' => $stu->id,
                'status' => 'active',
                'live_access' => true,
            ]);

            // Reset cached RequestGuard user in-process between requests (mimics independent HTTP requests)
            auth()->forgetGuards();

            $res = $this->actingAs($stu)
                ->withServerVariables(['REMOTE_ADDR' => '198.51.100.42'])
                ->postJson("/api/v1/sessions/{$session->session_id}/token");
            $this->assertEquals(
                200,
                $res->status(),
                "Failed at i={$i} limit=" . $res->headers->get('X-RateLimit-Limit') . ' rem=' . $res->headers->get('X-RateLimit-Remaining') . ' body=' . $res->getContent()
            );
        }

        // 3. Chat flood protection triggers HTTP 429 on burst > 40 messages/min by one user
        auth()->forgetGuards();
        for ($m = 1; $m <= 40; $m++) {
            $this->actingAs($creditStudent)
                ->postJson("/api/v1/sessions/{$session->session_id}/messages", [
                    'message' => "رسالة {$m}",
                ])->assertStatus(201);
        }

        $this->actingAs($creditStudent)
            ->postJson("/api/v1/sessions/{$session->session_id}/messages", [
                'message' => 'رسالة سبام رقم 41',
            ])->assertStatus(429);
    }
}
