<?php

namespace Tests\Feature;

use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\Order;
use App\Models\Role;
use App\Models\SessionRecording;
use App\Models\StudyCohort;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\File;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Symfony\Component\Process\Process;
use Tests\TestCase;

class UploadAndMediaSecurityTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();

        foreach ([Role::ADMIN, Role::TEACHER, Role::STUDENT] as $role) {
            Role::firstOrCreate(['name' => $role], ['label' => $role]);
        }
    }

    private function makeUser(string $role): User
    {
        $slug = Str::random(8);

        return User::create([
            'name' => "User {$slug}",
            'email' => "user.{$slug}@example.com",
            'password' => bcrypt('Password123!'),
            'role' => $role,
        ]);
    }

    private function cohortWithMember(): array
    {
        $teacher = $this->makeUser(Role::TEACHER);
        $student = $this->makeUser(Role::STUDENT);
        $cohort = StudyCohort::create([
            'teacher_id' => $teacher->id,
            'name' => 'Security cohort',
            'subject' => 'Math',
            'academic_level' => '3AS',
            'bundle_price' => 3000,
        ]);
        CohortMember::create([
            'cohort_id' => $cohort->id,
            'student_id' => $student->id,
            'status' => 'active',
            'joined_at' => now(),
        ]);

        return [$teacher, $student, $cohort];
    }

    public function test_chat_refuses_php_or_html_disguised_as_base64_attachment(): void
    {
        Storage::fake('public');
        [, $student, $cohort] = $this->cohortWithMember();

        foreach (['shell.php' => '<?php system($_GET["c"]); ?>', 'page.html' => '<html><script>alert(1)</script></html>'] as $name => $payload) {
            $this->actingAs($student, 'sanctum')
                ->postJson("/api/v1/cohorts/{$cohort->id}/chat/messages", [
                    'text' => 'file',
                    'message_type' => 'file',
                    'file_base64' => base64_encode($payload),
                    'file_name' => $name,
                ])
                ->assertStatus(422);
        }

        $this->assertSame([], Storage::disk('public')->allFiles('chat_files'));
    }

    public function test_chat_stores_real_image_with_extension_from_content_not_client_name(): void
    {
        Storage::fake('public');
        [, $student, $cohort] = $this->cohortWithMember();

        $png = base64_decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');
        $url = $this->actingAs($student, 'sanctum')
            ->postJson("/api/v1/cohorts/{$cohort->id}/chat/messages", [
                'text' => 'photo',
                'message_type' => 'image',
                'image_base64' => base64_encode($png),
                'file_name' => 'evil.php',
            ])
            ->assertStatus(201)
            ->json('data.image_url');

        $this->assertMatchesRegularExpression('#^/storage/chat_media/[0-9a-f-]+\.png$#', $url);
    }

    public function test_chat_rejects_script_links_and_normalizes_bare_domains(): void
    {
        [, $student, $cohort] = $this->cohortWithMember();

        $this->actingAs($student, 'sanctum')
            ->postJson("/api/v1/cohorts/{$cohort->id}/chat/messages", [
                'text' => 'x', 'message_type' => 'link', 'link_url' => 'javascript:alert(document.cookie)',
            ])
            ->assertStatus(422);

        $this->actingAs($student, 'sanctum')
            ->postJson("/api/v1/cohorts/{$cohort->id}/chat/messages", [
                'text' => 'x', 'message_type' => 'link', 'link_url' => 'www.example.dz/cours',
            ])
            ->assertStatus(201)
            ->assertJsonPath('data.link_url', 'https://www.example.dz/cours');
    }

    public function test_receipt_is_served_only_through_valid_signed_url(): void
    {
        Storage::fake('public');
        $admin = $this->makeUser(Role::ADMIN);
        [, $student, $cohort] = $this->cohortWithMember();

        Storage::disk('public')->put('receipts/r1.png', base64_decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='));
        $order = Order::create([
            'user_id' => $student->id,
            'cohort_id' => $cohort->id,
            'amount' => 3000,
            'currency' => 'DZD',
            'status' => Order::STATUS_PENDING,
            'payment_method' => 'BaridiMob',
            'receipt_image_path' => 'receipts/r1.png',
        ]);

        $receipts = $this->actingAs($admin, 'sanctum')->getJson('/api/v1/admin/receipts')->assertOk()->json();
        $signedUrl = (string) data_get($receipts, 'data.0.receipt_url');
        $this->assertStringContainsString('signature=', $signedUrl);
        $this->assertStringNotContainsString('/storage/receipts/', $signedUrl);

        $this->get($signedUrl)->assertOk()->assertHeader('X-Content-Type-Options', 'nosniff');

        // Unsigned or tampered links are refused.
        $this->get("/api/v1/media/receipts/{$order->id}")->assertStatus(403);
        $this->get(str_replace('signature=', 'signature=0', $signedUrl))->assertStatus(403);
    }

    public function test_teacher_cannot_republish_another_teachers_recording_path(): void
    {
        $victim = $this->makeUser(Role::TEACHER);
        $attacker = $this->makeUser(Role::TEACHER);

        $victimSession = ClassroomSession::create([
            'user_id' => $victim->id, 'title' => 'Victim', 'status' => ClassroomSession::STATUS_ENDED,
        ]);
        SessionRecording::create([
            'classroom_session_id' => $victimSession->id,
            'teacher_id' => $victim->id,
            'title' => 'Paid lesson',
            'video_storage_path' => 'recordings/cohort_1/paid.mp4',
        ]);

        $attackerCohort = StudyCohort::create([
            'teacher_id' => $attacker->id, 'name' => 'A', 'subject' => 'Math', 'academic_level' => '3AS',
        ]);
        $attackerSession = ClassroomSession::create([
            'user_id' => $attacker->id, 'title' => 'Mine', 'status' => ClassroomSession::STATUS_ENDED,
        ]);

        $publish = fn (array $overrides) => $this->actingAs($attacker, 'sanctum')
            ->postJson("/api/v1/teacher/cohorts/{$attackerCohort->id}/recordings", array_merge([
                'classroom_session_id' => $attackerSession->id,
                'title' => 'Stolen',
                'video_storage_path' => 'recordings/cohort_1/paid.mp4',
            ], $overrides));

        $publish([])->assertStatus(403);
        $publish(['video_storage_path' => '../../.env'])->assertStatus(422);
        $publish(['classroom_session_id' => $victimSession->id, 'video_storage_path' => 'recordings/mine.mp4'])->assertStatus(404);
        $publish(['video_storage_path' => 'https://videos.example.com/lesson.mp4'])->assertStatus(201);
    }

    /**
     * Runs the production router (server.php) in a child PHP process against a temporary
     * public/ tree. Output "LARAVEL" means the request was handed to index.php (blocked as a
     * static file); empty output means the built-in server would serve the file directly.
     */
    public function test_production_router_blocks_private_uploads_and_active_content(): void
    {
        $root = storage_path('framework/testing/router_' . Str::random(6));
        $public = "{$root}/public";
        File::ensureDirectoryExists("{$public}/storage/receipts");
        File::ensureDirectoryExists("{$public}/storage/recordings/cohort_1");
        File::ensureDirectoryExists("{$public}/storage/chat_media");
        File::ensureDirectoryExists("{$public}/storage/backups");
        File::ensureDirectoryExists("{$public}/app");
        File::put("{$public}/index.php", '<?php echo "LARAVEL";');
        File::put("{$public}/storage/receipts/r.jpg", 'x');
        File::put("{$public}/storage/recordings/cohort_1/v.mp4", 'x');
        File::put("{$public}/storage/chat_media/ok.png", 'x');
        File::put("{$public}/storage/backups/pindo-db-20261211-020000-abcdef.jsonl.gz", 'x');
        File::put("{$public}/storage/chat_media/evil.php", '<?php echo "PWNED";');
        File::put("{$public}/storage/chat_media/evil.html", '<script></script>');
        File::put("{$public}/app/main.dart.js", 'x');

        $route = function (string $uri) use ($public): string {
            $process = new Process([PHP_BINARY, base_path('server.php')], $public, ['REQUEST_URI' => $uri]);
            $process->mustRun();

            return trim($process->getOutput());
        };

        try {
            $this->assertSame('LARAVEL', $route('/storage/receipts/r.jpg'));
            $this->assertSame('LARAVEL', $route('/storage//receipts/r.jpg'));
            $this->assertSame('LARAVEL', $route('/storage/chat_media/../receipts/r.jpg'));
            $this->assertSame('LARAVEL', $route('/storage/recordings/cohort_1/v.mp4'));
            $this->assertSame('LARAVEL', $route('/storage/chat_media/evil.php'));
            $this->assertSame('LARAVEL', $route('/storage/chat_media/evil.html'));
            $this->assertSame('LARAVEL', $route('/index.php'));
            $this->assertSame('LARAVEL', $route('/storage/backups/pindo-db-20261211-020000-abcdef.jsonl.gz'));

            $this->assertSame('', $route('/storage/chat_media/ok.png'));
            $this->assertSame('', $route('/app/main.dart.js'));
        } finally {
            File::deleteDirectory($root);
        }
    }
}
