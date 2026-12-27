<?php

namespace App\Services\Chat;

use App\Models\CohortChatMessage;
use App\Models\CohortMessageRead;
use App\Models\StudyCohort;
use App\Models\User;
use Illuminate\Support\Carbon;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

/**
 * Reads the chat room of a cohort. Every open room asks every 3 seconds, so an answer with nothing
 * new must cost almost nothing, and its size must not grow with the number of members: who read a
 * message is only told for the messages of the person asking (the app shows it nowhere else).
 */
class CohortChatFeed
{
    public const LATEST = 100;

    /** Changes with every message, reaction, pin and deletion in the room (see CohortChatMessage). */
    public function version(int $cohortId): string
    {
        return Cache::remember(self::versionKey($cohortId), now()->addDay(), fn () => Str::random(12));
    }

    public static function touch(int $cohortId): void
    {
        Cache::put(self::versionKey($cohortId), Str::random(12), now()->addDay());
    }

    private static function versionKey(int $cohortId): string
    {
        return "cohort-chat:version:{$cohortId}";
    }

    /** Marks the messages of the others as delivered and read, once per version of the room. */
    public function markRead(StudyCohort $cohort, User $user, string $version): void
    {
        $seenKey = "cohort-chat:seen:{$cohort->id}:{$user->id}";
        if (Cache::get($seenKey) === $version) {
            return;
        }

        // One statement, whatever the number of messages; a second request of the same person adds nothing.
        $now = now()->toDateTimeString();
        CohortMessageRead::query()->toBase()->insertOrIgnoreUsing(
            ['message_id', 'user_id', 'delivered_at', 'read_at', 'created_at', 'updated_at'],
            $this->unread([$cohort->id], $user->id)->select('m.id')
                ->selectRaw('?, ?, ?, ?, ?', [$user->id, $now, $now, $now, $now]),
        );
        Cache::put($seenKey, $version, now()->addHours(6));
    }

    /** @param list<int> $cohortIds @return Collection<int, int> cohort id => messages this person has not read */
    public function unreadCounts(array $cohortIds, int $userId): Collection
    {
        return $this->unread($cohortIds, $userId)
            ->groupBy('m.cohort_id')
            ->selectRaw('m.cohort_id, count(*) as unread')
            ->pluck('unread', 'cohort_id')
            ->map(fn ($n) => (int) $n);
    }

    /** @param list<int> $cohortIds @return Collection<int, CohortChatMessage> cohort id => newest message */
    public function newestMessages(array $cohortIds): Collection
    {
        $ids = CohortChatMessage::whereIn('cohort_id', $cohortIds)->groupBy('cohort_id')->selectRaw('max(id) as id')->pluck('id');

        return CohortChatMessage::with('sender:id,name')->whereIn('id', $ids)->get()->keyBy('cohort_id');
    }

    /** @return Collection<int, CohortChatMessage> oldest first */
    public function latest(StudyCohort $cohort): Collection
    {
        return CohortChatMessage::where('cohort_id', $cohort->id)
            ->with('sender:id,name,role')
            ->orderByDesc('created_at')->orderByDesc('id')
            ->limit(self::LATEST)
            ->get()
            ->reverse()
            ->values();
    }

    /**
     * How many members have read each message. @param Collection<int, CohortChatMessage> $messages
     *
     * @return Collection<int, int> message id => readers
     */
    public function readCounts(StudyCohort $cohort, Collection $messages): Collection
    {
        if ($messages->isEmpty()) {
            return collect();
        }

        return CohortMessageRead::query()
            ->whereIn('message_id', $messages->pluck('id'))
            ->whereNotNull('read_at')
            ->where(fn ($q) => $q
                ->whereIn('user_id', $cohort->members()->where('status', 'active')->select('student_id'))
                ->orWhere('user_id', (int) $cohort->teacher_id))
            ->groupBy('message_id')
            ->selectRaw('message_id, count(*) as readers')
            ->pluck('readers', 'message_id')
            ->map(fn ($n) => (int) $n);
    }

    /** Active students and the teacher. */
    public function membersCount(StudyCohort $cohort): int
    {
        return $cohort->members()->where('status', 'active')->where('student_id', '!=', (int) $cohort->teacher_id)->distinct()->count('student_id')
            + ($cohort->teacher_id ? 1 : 0);
    }

    /** @return Collection<int, array{user_id: int, name: string, role: string}> */
    public function participants(StudyCohort $cohort): Collection
    {
        $people = $cohort->members()
            ->where('status', 'active')
            ->with('student:id,name')
            ->get(['id', 'cohort_id', 'student_id'])
            ->map(fn ($m) => ['user_id' => $m->student_id, 'name' => $m->student?->name ?? 'طالب', 'role' => 'student'])
            ->toBase();

        $cohort->loadMissing('teacher:id,name');
        if ($cohort->teacher) {
            $people->push(['user_id' => $cohort->teacher->id, 'name' => $cohort->teacher->name, 'role' => 'teacher']);
        }

        return $people->unique('user_id')->values();
    }

    /**
     * Who has read a message and who has not.
     *
     * @param Collection<int, array{user_id: int, name: string, role: string}> $participants
     * @param Collection<int, object> $reads rows of this message
     * @return array{read_by: list<array<string, mixed>>, unread_by: list<array<string, mixed>>}
     */
    public function readers(CohortChatMessage $message, Collection $participants, Collection $reads): array
    {
        $reads = $reads->whereNotNull('read_at')->keyBy('user_id');
        $read = [];
        $unread = [];
        foreach ($participants as $person) {
            if ($person['user_id'] === $message->sender_id) {
                continue;
            }
            $mark = $reads->get($person['user_id']);
            if ($mark) {
                $read[] = $person + ['read_at' => Carbon::parse($mark->read_at)->toIso8601String()];
            } else {
                $unread[] = $person;
            }
        }

        return ['read_by' => $read, 'unread_by' => $unread];
    }

    /** @param list<int> $cohortIds */
    private function unread(array $cohortIds, int $userId): \Illuminate\Database\Query\Builder
    {
        return DB::table('cohort_chat_messages as m')
            ->leftJoin('cohort_message_reads as r', fn ($join) => $join
                ->on('r.message_id', '=', 'm.id')->where('r.user_id', $userId)->whereNotNull('r.read_at'))
            ->whereIn('m.cohort_id', $cohortIds)
            ->where('m.sender_id', '!=', $userId)
            ->whereNull('r.id');
    }
}
