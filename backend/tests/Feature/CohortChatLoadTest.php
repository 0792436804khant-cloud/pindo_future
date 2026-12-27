<?php

namespace Tests\Feature;

use App\Models\CohortChatMessage;
use App\Models\CohortMember;
use App\Models\CohortMessageRead;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Tests\TestCase;

/** An open chat room asks every 3 seconds: the answers stay small and cheap in big cohorts. */
class CohortChatLoadTest extends TestCase
{
    use RefreshDatabase;

    private StudyCohort $cohort;

    private User $teacher;

    /** @var list<User> */
    private array $students = [];

    protected function setUp(): void
    {
        parent::setUp();
        $this->teacher = $this->person(Role::TEACHER);
        $this->cohort = StudyCohort::create([
            'teacher_id' => $this->teacher->id, 'name' => 'فوج', 'subject' => 'x', 'academic_level' => '3AS', 'bundle_price' => 1000,
        ]);
        for ($i = 0; $i < 6; $i++) {
            $this->students[] = $student = $this->person(Role::STUDENT);
            CohortMember::create(['cohort_id' => $this->cohort->id, 'student_id' => $student->id, 'status' => 'active', 'joined_at' => now()]);
        }
    }

    private function person(string $role): User
    {
        return User::create([
            'name' => 'مستخدم', 'email' => uniqid($role, true) . '@test.dz', 'password' => 'password123', 'role' => $role,
        ]);
    }

    private function say(User $who, string $text): CohortChatMessage
    {
        return CohortChatMessage::create(['cohort_id' => $this->cohort->id, 'sender_id' => $who->id, 'text' => $text, 'message_type' => 'text', 'reactions' => []]);
    }

    private function room(User $who, array $query = [])
    {
        return $this->actingAs($who, 'sanctum')->getJson("/api/v1/cohorts/{$this->cohort->id}/chat/messages?" . http_build_query($query))->assertOk();
    }

    public function test_a_room_without_news_answers_in_one_line_and_every_change_is_noticed(): void
    {
        $message = $this->say($this->teacher, 'مرحبا');
        $version = $this->room($this->students[0])->assertJsonCount(1, 'data.messages')->json('data.version');

        $this->room($this->students[0], ['known_version' => $version])
            ->assertJsonPath('data.unchanged', true)->assertJsonMissingPath('data.messages');

        $changes = [
            fn () => $this->say($this->students[1], 'سؤال'),
            fn () => $this->actingAs($this->students[1], 'sanctum')->postJson("/api/v1/cohorts/{$this->cohort->id}/chat/messages/{$message->id}/react", ['emoji' => '👍'])->assertOk(),
            fn () => $this->actingAs($this->teacher, 'sanctum')->postJson("/api/v1/cohorts/{$this->cohort->id}/chat/messages/{$message->id}/pin")->assertOk(),
            fn () => $message->fresh()->delete(),
        ];
        foreach ($changes as $change) {
            $change();
            $next = $this->room($this->students[0], ['known_version' => $version])->assertJsonMissingPath('data.unchanged')->json('data.version');
            $this->assertNotSame($version, $next);
            $version = $next;
        }
    }

    public function test_someone_outside_the_cohort_learns_nothing_even_with_the_version(): void
    {
        $version = $this->room($this->students[0])->json('data.version');
        $this->actingAs($this->person(Role::STUDENT), 'sanctum')
            ->getJson("/api/v1/cohorts/{$this->cohort->id}/chat/messages?known_version={$version}")->assertForbidden();
    }

    public function test_the_names_of_the_readers_are_only_told_to_the_sender(): void
    {
        $message = $this->say($this->teacher, 'درس اليوم');
        $this->room($this->students[0])->assertJsonPath('data.messages.0.read_by', [])->assertJsonPath('data.messages.0.unread_by', []);

        $this->room($this->teacher)->assertJsonPath('data.messages.0.read_count', 1)
            ->assertJsonCount(1, 'data.messages.0.read_by')->assertJsonCount(5, 'data.messages.0.unread_by');

        // New apps ask for the names of one message, when it is opened.
        $this->room($this->teacher, ['receipts' => 'counts'])->assertJsonPath('data.messages.0.read_count', 1)
            ->assertJsonPath('data.messages.0.total_recipients', 6)->assertJsonPath('data.messages.0.unread_by', []);
        $url = "/api/v1/cohorts/{$this->cohort->id}/chat/messages/{$message->id}/readers";
        $this->actingAs($this->teacher, 'sanctum')->getJson($url)->assertOk()
            ->assertJsonPath('data.read_by.0.user_id', $this->students[0]->id)->assertJsonCount(5, 'data.unread_by');
        $this->actingAs($this->students[0], 'sanctum')->getJson($url)->assertForbidden();
    }

    public function test_the_work_does_not_grow_with_the_messages_or_the_rooms(): void
    {
        $count = function (callable $work): int {
            DB::flushQueryLog();
            DB::enableQueryLog();
            $work();

            return count(DB::getQueryLog());
        };
        $this->say($this->teacher, '1');
        $this->say($this->students[0], '2');
        $this->room($this->students[0]);
        $few = $count(fn () => $this->room($this->students[0]));
        for ($i = 0; $i < 30; $i++) {
            $this->say($this->students[$i % 6], (string) $i);
        }
        $this->room($this->students[0])->assertJsonCount(32, 'data.messages');
        $this->assertLessThanOrEqual($few, $count(fn () => $this->room($this->students[0])));
        $this->assertSame(26, CohortMessageRead::where('user_id', $this->students[0]->id)->count());

        $rooms = fn () => $this->actingAs($this->students[1], 'sanctum')->getJson('/api/v1/cohorts/chats')->assertOk();
        $one = $count($rooms);
        $this->travel(1)->minutes(); // the new rooms come first
        for ($i = 0; $i < 4; $i++) {
            $other = StudyCohort::create(['teacher_id' => $this->teacher->id, 'name' => "ف{$i}", 'subject' => 'x', 'academic_level' => '3AS', 'bundle_price' => 1000]);
            CohortMember::create(['cohort_id' => $other->id, 'student_id' => $this->students[1]->id, 'status' => 'active', 'joined_at' => now()]);
            CohortChatMessage::create(['cohort_id' => $other->id, 'sender_id' => $this->teacher->id, 'text' => "x{$i}", 'message_type' => 'text']);
        }
        $this->assertLessThanOrEqual($one, $count($rooms));
        $rooms()->assertJsonPath('data.total_unread', 4 + 27)->assertJsonPath('data.rooms.0.members_count', 2);
    }
}
