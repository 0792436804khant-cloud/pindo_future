<?php

namespace App\Console\Commands;

use App\Models\AppNotification;
use App\Models\ClassroomSession;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\User;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;

class SeedLoadTestDataCommand extends Command
{
    protected $signature = 'pindo:seed-loadtest
        {--students=3000 : Number of synthetic students to generate (supports 30000+)}
        {--parents=1500 : Number of synthetic parents (2 students per parent)}
        {--teachers=60 : Number of synthetic teachers}
        {--cohorts=120 : Number of cohorts across teachers}
        {--months=3 : Months of historical sessions, recordings & chat}
        {--storm-size=320 : Number of active enrolled students in the 18:00 Join Storm cohort}
        {--tokens=320 : Number of Sanctum API tokens to export into loadtest_manifest.json}
        {--force-staging : Allow running on non-local staging environment}';

    protected $description = 'Generate high-scale realistic synthetic Arabic/French/Darja load-test data strictly tagged with @loadtest.local.';

    public function handle(): int
    {
        // Strict production safety guard
        if (app()->environment('production') && ! $this->option('force-staging')) {
            $this->error('ABORTED: pindo:seed-loadtest cannot run when APP_ENV=production. Use an isolated staging environment.');
            return self::FAILURE;
        }

        // Prevent accidental outbound mail/SMS during load seeding
        config(['mail.default' => 'array']);

        $studentsCount = max(10, (int) $this->option('students'));
        $parentsCount = max(5, (int) $this->option('parents'));
        $teachersCount = max(5, (int) $this->option('teachers'));
        $cohortsCount = max(10, (int) $this->option('cohorts'));
        $monthsHistory = max(1, (int) $this->option('months'));
        $stormSize = min($studentsCount, max(10, (int) $this->option('storm-size')));
        $tokensCount = min($studentsCount, max(10, (int) $this->option('tokens')));

        $this->info("Seeding @loadtest.local dataset: {$teachersCount} teachers, {$cohortsCount} cohorts, {$studentsCount} students, {$parentsCount} parents, {$monthsHistory} months history...");

        $passwordHash = Hash::make('LoadTest#2026!');
        $now = now()->utc();
        $nowStr = $now->toDateTimeString();

        $studentRoleId = Role::firstOrCreate(['name' => Role::STUDENT], ['label' => 'Student'])->id;
        $teacherRoleId = Role::firstOrCreate(['name' => Role::TEACHER], ['label' => 'Teacher'])->id;
        $parentRoleId = Role::firstOrCreate(['name' => Role::PARENT], ['label' => 'Parent'])->id;

        // Clean any leftover loadtest dataset first so seed is idempotent
        $this->callSilent('pindo:cleanup-loadtest', ['--force' => true]);

        $arabicFirst = ['أمين', 'مريم', 'ياسين', 'سارة', 'عمر', 'فاطمة', 'إيمان', 'رضوان', 'كنزة', 'عبد الرحمان', 'نسرين', 'بلال'];
        $frenchFirst = ['Amine', 'Lina', 'Mehdi', 'Inès', 'Yacine', 'Camélia', 'Rayan', 'Nour', 'Samy', 'Kenza'];
        $lastNames = ['بن علي', 'قادري', 'مختاري', 'بوزيد', 'أيت أحمد', "M'Barek", 'Benali', 'Zennir', 'Khelifi'];
        $subjects = ['الرياضيات', 'الفيزياء', 'علوم الطبيعة', 'Français', 'Anglais', 'الفلسفة'];
        $darjaMessages = [
            'سلام أستاذ 👋 وقتاش تبدأ الحصة تع الـ 18:00؟',
            'يعطيك الصحة أستاذ شرح واضح بزاف 🔥📚',
            'Bonjour professeur, est-ce que le résumé PDF est dans la bibliothèque ?',
            'أستاذ عافاك عاودلنا هاد النقطة في الدوال الأسية مع التمرين رقم 4 🙏',
            'راهو البث يمشي هايل 1080p بلا تقطاع — شكرااا 💯🇩🇿',
            "Attention à l'équation différentielle y' + 2y = e^(-x) ! (RTL/LTR mix test ✅)",
        ];

        // 1. Insert Teachers
        $teacherRows = [];
        for ($i = 1; $i <= $teachersCount; $i++) {
            $name = ($arabicFirst[$i % count($arabicFirst)]) . ' ' . ($lastNames[$i % count($lastNames)]);
            $teacherRows[] = [
                'name' => $name,
                'email' => "tch_{$i}@loadtest.local",
                'phone' => sprintf('+21359910%04d', $i),
                'password' => $passwordHash,
                'role' => Role::TEACHER,
                'teacher_id' => sprintf('LT_TEA_%05d', $i),
                'wilaya' => 'الجزائر العاصمة',
                'is_verified' => true,
                'verification_status' => 'verified',
                'created_at' => $nowStr,
                'updated_at' => $nowStr,
            ];
        }
        foreach (array_chunk($teacherRows, 500) as $chunk) {
            DB::table('users')->insert($chunk);
        }
        $teacherIds = User::where('email', 'like', 'tch_%@loadtest.local')->orderBy('id')->pluck('id')->all();

        // 2. Insert Parents
        $parentRows = [];
        for ($i = 1; $i <= $parentsCount; $i++) {
            $name = ($frenchFirst[$i % count($frenchFirst)]) . ' ' . ($lastNames[$i % count($lastNames)]);
            $parentRows[] = [
                'name' => $name,
                'email' => "par_{$i}@loadtest.local",
                'phone' => sprintf('+21359920%04d', $i),
                'password' => $passwordHash,
                'role' => Role::PARENT,
                'wilaya' => 'وهران',
                'created_at' => $nowStr,
                'updated_at' => $nowStr,
            ];
        }
        foreach (array_chunk($parentRows, 500) as $chunk) {
            DB::table('users')->insert($chunk);
        }
        $parentIds = User::where('email', 'like', 'par_%@loadtest.local')->orderBy('id')->pluck('id')->all();

        // 3. Insert Students (in chunks of 500 so SQLite/PostgreSQL handles 30,000+ rows cleanly)
        $studentRows = [];
        for ($i = 1; $i <= $studentsCount; $i++) {
            $baseName = ($i % 2 === 0 ? $arabicFirst[$i % count($arabicFirst)] : $frenchFirst[$i % count($frenchFirst)]);
            $name = "{$baseName} " . $lastNames[$i % count($lastNames)];
            $studentRows[] = [
                'name' => $name,
                'email' => "stu_{$i}@loadtest.local",
                'phone' => sprintf('+2135993%05d', $i),
                'password' => $passwordHash,
                'role' => Role::STUDENT,
                'student_id' => sprintf('LT_STU_%06d', $i),
                'guardian_link_code' => sprintf('PINDO-LT-%06d', $i),
                'wilaya' => 'قسنطينة',
                'academic_level' => '3AS',
                'stream' => 'علوم تجريبية',
                'created_at' => $nowStr,
                'updated_at' => $nowStr,
            ];
        }
        foreach (array_chunk($studentRows, 500) as $chunk) {
            DB::table('users')->insert($chunk);
        }
        $studentIds = User::where('email', 'like', 'stu_%@loadtest.local')->orderBy('id')->pluck('id')->all();

        // Assign pivot roles in batches
        $rolePivot = [];
        foreach ($teacherIds as $id) {
            $rolePivot[] = ['user_id' => $id, 'role_id' => $teacherRoleId];
        }
        foreach ($parentIds as $id) {
            $rolePivot[] = ['user_id' => $id, 'role_id' => $parentRoleId];
        }
        foreach ($studentIds as $id) {
            $rolePivot[] = ['user_id' => $id, 'role_id' => $studentRoleId];
        }
        foreach (array_chunk($rolePivot, 1000) as $chunk) {
            DB::table('role_user')->insert($chunk);
        }

        // 4. Link Parents -> Children (~2 students per parent)
        $psRows = [];
        foreach ($studentIds as $idx => $studentId) {
            $parentId = $parentIds[$idx % count($parentIds)];
            $psRows[] = [
                'parent_id' => $parentId,
                'student_id' => $studentId,
                'relationship' => 'ولي شرعي',
                'status' => 'active',
                'linked_at' => $nowStr,
                'created_at' => $nowStr,
                'updated_at' => $nowStr,
            ];
        }
        foreach (array_chunk($psRows, 500) as $chunk) {
            DB::table('parent_student')->insert($chunk);
        }

        // 5. Create Cohorts (Cohort #1 is the mega 18:00 Join Storm cohort)
        $cohortRows = [];
        for ($i = 1; $i <= $cohortsCount; $i++) {
            $teacherId = $teacherIds[($i - 1) % count($teacherIds)];
            $cohortRows[] = [
                'cohort_code' => $i === 1 ? 'LOADTEST-STORM-1800' : sprintf('LOADTEST-COH-%04d', $i),
                'teacher_id' => $teacherId,
                'name' => $i === 1 ? 'فوج العاصفة التجريبي 18:00 ⚡' : "فوج {$subjects[$i % count($subjects)]} #{$i}",
                'subject' => $subjects[$i % count($subjects)],
                'academic_level' => '3AS',
                'stream' => 'علوم تجريبية',
                'max_students' => $i === 1 ? 1000 : 100,
                'monthly_price' => 2500,
                'live_sessions_price' => 2000,
                'library_price' => 500,
                'bundle_price' => 2500,
                'include_library' => true,
                'is_active' => true,
                'created_at' => $nowStr,
                'updated_at' => $nowStr,
            ];
        }
        foreach (array_chunk($cohortRows, 200) as $chunk) {
            DB::table('study_cohorts')->insert($chunk);
        }
        $cohorts = StudyCohort::where('cohort_code', 'like', 'LOADTEST-%')->orderBy('id')->get();
        $stormCohort = $cohorts->first();

        // 6. Enroll storm students in Cohort #1 + distribute all students across 3 cohorts each
        $memberRows = [];
        $seenPairs = [];
        foreach ($studentIds as $idx => $studentId) {
            if ($idx < $stormSize) {
                $pairKey = "{$stormCohort->id}:{$studentId}";
                $seenPairs[$pairKey] = true;
                $memberRows[] = [
                    'cohort_id' => $stormCohort->id,
                    'student_id' => $studentId,
                    'status' => 'active',
                    'live_access' => true,
                    'library_access' => true,
                    'sessions_quota' => 20,
                    'sessions_attended' => 0,
                    'joined_at' => $nowStr,
                    'created_at' => $nowStr,
                    'updated_at' => $nowStr,
                ];
            }

            for ($k = 1; $k <= 3; $k++) {
                $c = $cohorts[($idx + $k * 7) % $cohorts->count()];
                $pairKey = "{$c->id}:{$studentId}";
                if (isset($seenPairs[$pairKey])) {
                    continue;
                }
                $seenPairs[$pairKey] = true;
                $memberRows[] = [
                    'cohort_id' => $c->id,
                    'student_id' => $studentId,
                    'status' => 'active',
                    'live_access' => true,
                    'library_access' => ($idx % 4 !== 0),
                    'sessions_quota' => 12,
                    'sessions_attended' => $idx % 5,
                    'joined_at' => $nowStr,
                    'created_at' => $nowStr,
                    'updated_at' => $nowStr,
                ];
            }
        }
        foreach (array_chunk($memberRows, 500) as $chunk) {
            DB::table('cohort_members')->insert($chunk);
        }

        // 7. Create Active Live Storm Session + months of past/future sessions + recordings + chat messages
        $stormSession = ClassroomSession::create([
            'session_id' => 'LOADTEST_SES_1800',
            'user_id' => $stormCohort->teacher_id,
            'cohort_id' => $stormCohort->id,
            'title' => 'حصة المراجعة النهائية — عاصفة الدخول 18:00',
            'status' => ClassroomSession::STATUS_ACTIVE,
            'max_participants' => 1000,
            'scheduled_at' => $now->copy()->subMinutes(2),
            'started_at' => $now->copy()->subMinutes(1),
            'settings' => [
                'allow_chat' => true,
                'mute_on_entry' => true,
                'recording_enabled' => true,
                'duration_minutes' => 300,
            ],
        ]);

        $sessionRows = [];
        foreach ($cohorts->take(60) as $cIdx => $c) {
            for ($m = 1; $m <= $monthsHistory * 4; $m++) {
                $pastDate = $now->copy()->subDays($m * 7)->toDateTimeString();
                $sessionRows[] = [
                    'session_id' => sprintf('LOADTEST_H_%d_%d', $c->id, $m),
                    'user_id' => $c->teacher_id,
                    'cohort_id' => $c->id,
                    'title' => "حصة أرشيفية #{$m} — {$c->subject}",
                    'status' => ClassroomSession::STATUS_ENDED,
                    'max_participants' => 200,
                    'scheduled_at' => $pastDate,
                    'started_at' => $pastDate,
                    'ended_at' => $pastDate,
                    'settings' => json_encode(['allow_chat' => true, 'recording_enabled' => true, 'duration_minutes' => 120]),
                    'created_at' => $pastDate,
                    'updated_at' => $pastDate,
                ];
            }
            $futureDate = $now->copy()->addHours(2 + ($cIdx % 12))->toDateTimeString();
            $sessionRows[] = [
                'session_id' => sprintf('LOADTEST_F_%d', $c->id),
                'user_id' => $c->teacher_id,
                'cohort_id' => $c->id,
                'title' => "حصة قادمة — {$c->subject}",
                'status' => ClassroomSession::STATUS_SCHEDULED,
                'max_participants' => 200,
                'scheduled_at' => $futureDate,
                'started_at' => null,
                'ended_at' => null,
                'settings' => json_encode(['allow_chat' => true, 'recording_enabled' => true, 'duration_minutes' => 180]),
                'created_at' => $nowStr,
                'updated_at' => $nowStr,
            ];
        }
        foreach (array_chunk($sessionRows, 300) as $chunk) {
            DB::table('classroom_sessions')->insert($chunk);
        }

        // Seed historical recordings across past cohorts
        $endedSampleSessions = ClassroomSession::where('session_id', 'like', 'LOADTEST_H_%')->limit(150)->get();
        $recRows = [];
        foreach ($endedSampleSessions as $idx => $s) {
            $recRows[] = [
                'recording_code' => sprintf('LT_REC_%06d', $idx + 1),
                'classroom_session_id' => $s->id,
                'cohort_id' => $s->cohort_id,
                'teacher_id' => $s->user_id,
                'title' => "تسجيل {$s->title}",
                'description' => 'تسجيل اختبار ضغط 1080p طويل المدة',
                'video_storage_path' => "recordings/loadtest/LT_REC_{$idx}.mp4",
                'storage_disk' => 'public',
                'save_mode' => 'live_capture',
                'mime_type' => 'video/mp4',
                'processing_status' => 'ready',
                'duration_seconds' => 14400, // 4h recording
                'file_size_bytes' => 4294967296, // ~4 GB metadata simulation
                'is_published' => true,
                'views_count' => $idx * 3,
                'created_at' => $s->created_at?->toDateTimeString() ?? $nowStr,
                'updated_at' => $nowStr,
            ];
        }
        foreach (array_chunk($recRows, 200) as $chunk) {
            DB::table('session_recordings')->insert($chunk);
        }

        // Seed realistic Arabic/French/Darja cohort chat history on storm cohort + top 20 cohorts
        $chatRows = [];
        for ($i = 0; $i < 400; $i++) {
            $senderId = $i % 5 === 0 ? $stormCohort->teacher_id : $studentIds[$i % $stormSize];
            $senderRole = $senderId === $stormCohort->teacher_id ? 'teacher' : 'student';
            $ts = $now->copy()->subMinutes(400 - $i)->toDateTimeString();
            $chatRows[] = [
                'cohort_id' => $stormCohort->id,
                'sender_id' => $senderId,
                'sender_role' => $senderRole,
                'message_type' => 'text',
                'text' => $darjaMessages[$i % count($darjaMessages)] . " (#{$i})",
                'is_pinned' => $i === 0,
                'created_at' => $ts,
                'updated_at' => $ts,
            ];
        }
        foreach (array_chunk($chatRows, 200) as $chunk) {
            DB::table('cohort_chat_messages')->insert($chunk);
        }

        // 8. Export Sanctum tokens manifest for k6 / HTTP load benchmark runner
        $stormStudentTokens = [];
        $tokenUsers = User::whereIn('id', array_slice($studentIds, 0, $tokensCount))->get();
        foreach ($tokenUsers as $u) {
            $stormStudentTokens[] = [
                'id' => $u->id,
                'email' => $u->email,
                'token' => $u->createToken('LoadTestRunner')->plainTextToken,
            ];
        }

        $parentTokens = [];
        foreach (User::whereIn('id', array_slice($parentIds, 0, min(50, count($parentIds))))->get() as $p) {
            $childId = DB::table('parent_student')->where('parent_id', $p->id)->value('student_id');
            $parentTokens[] = [
                'id' => $p->id,
                'child_id' => $childId,
                'token' => $p->createToken('LoadTestParentRunner')->plainTextToken,
            ];
        }

        $outsiderUser = User::where('id', end($studentIds))->first();
        $outsiderToken = $outsiderUser ? $outsiderUser->createToken('LoadTestOutsider')->plainTextToken : null;
        $stormTeacher = User::find($stormCohort->teacher_id);
        $teacherToken = $stormTeacher?->createToken('LoadTestTeacher')->plainTextToken;
        $adminUser = User::where('role', Role::ADMIN)->first();
        $adminToken = $adminUser?->createToken('LoadTestAdmin')->plainTextToken;

        $manifest = [
            'generated_at' => $now->toIso8601String(),
            'storm_session_id' => $stormSession->session_id,
            'storm_cohort_id' => $stormCohort->id,
            'storm_cohort_code' => $stormCohort->cohort_code,
            'sample_recording_id' => DB::table('session_recordings')->where('recording_code', 'like', 'LT_REC_%')->value('id'),
            'teacher' => ['id' => $stormTeacher?->id, 'token' => $teacherToken],
            'admin' => ['id' => $adminUser?->id, 'token' => $adminToken],
            'outsider_student' => ['id' => $outsiderUser?->id, 'token' => $outsiderToken],
            'students' => $stormStudentTokens,
            'parents' => $parentTokens,
        ];

        Storage::disk('local')->put('loadtest_manifest.json', json_encode($manifest, JSON_PRETTY_PRINT));

        $this->info('✅ Synthetic load-test dataset ready! Manifest: storage/app/private/loadtest_manifest.json');
        return self::SUCCESS;
    }
}
