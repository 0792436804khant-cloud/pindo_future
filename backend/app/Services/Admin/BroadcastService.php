<?php

namespace App\Services\Admin;

use App\Models\CohortMember;
use App\Models\ParentStudent;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\NotificationService;
use App\Support\Admin\AcademicLevels;
use Illuminate\Database\Eloquent\Builder;

/** Announcements from the administration to a chosen audience (in-app + push). */
class BroadcastService
{
    public const TYPE = 'admin_announcement';

    public const MAX_RECIPIENTS = 50000;

    public function __construct(
        private readonly NotificationService $notifications,
        private readonly StaffScopeService $scopes,
        private readonly AuditLogger $audit,
    ) {}

    /**
     * A chosen cohort is the whole choice: wilaya and level are not looked at, because many students
     * never wrote theirs and would be left out of a message meant for their own cohort.
     *
     * @param array{roles?: list<string>, wilayas?: list<int>, levels?: list<string>, cohort_id?: ?int} $audience
     */
    public function audienceQuery(array $audience, User $actor): Builder
    {
        $roles = array_values(array_intersect((array) ($audience['roles'] ?? []), ['student', 'teacher', 'parent']));
        $query = User::query()->whereIn('role', $roles ?: ['student'])->whereNull('suspended_at');

        if (! empty($audience['cohort_id'])) {
            return $this->scopes->users($query->whereIn('id', $this->peopleOfCohort((int) $audience['cohort_id'], $roles ?: ['student'])), $actor, 'student');
        }
        if (! empty($audience['wilayas'])) {
            $query->whereIn('wilaya', array_map('intval', $audience['wilayas']));
        }
        if (! empty($audience['levels'])) {
            $fragments = AcademicLevels::fragments($audience['levels']);
            $query->where(function (Builder $q) use ($fragments) {
                foreach ($fragments as $f) {
                    $q->orWhereRaw('LOWER(academic_level) LIKE ?', ['%' . $f . '%']);
                }
            });
        }

        // A regional supervisor only reaches people inside their own wilayas / levels.
        return $this->scopes->users($query, $actor, 'student');
    }

    /** Members of the cohort, its teacher and the members' parents, for the chosen roles. */
    private function peopleOfCohort(int $cohortId, array $roles): array
    {
        $members = CohortMember::where('cohort_id', $cohortId)->where('status', 'active')->pluck('student_id');

        return collect()
            ->when(in_array('student', $roles, true), fn ($ids) => $ids->merge($members))
            ->when(in_array('teacher', $roles, true), fn ($ids) => $ids->push(StudyCohort::whereKey($cohortId)->value('teacher_id')))
            ->when(in_array('parent', $roles, true), fn ($ids) => $ids->merge(
                ParentStudent::whereIn('student_id', $members)->where('status', 'active')->pluck('parent_id')))
            ->filter()->unique()->values()->all();
    }

    /** People of the chosen roles who never wrote their wilaya, so that a wilaya filter misses them. */
    public function withoutWilaya(array $audience, User $actor): int
    {
        if (empty($audience['wilayas']) || ! empty($audience['cohort_id'])) {
            return 0;
        }

        return $this->audienceQuery(['wilayas' => []] + $audience, $actor)->whereNull('wilaya')->count();
    }

    public function count(array $audience, User $actor): int
    {
        return $this->audienceQuery($audience, $actor)->count();
    }

    public function send(array $audience, string $title, string $body, User $actor): int
    {
        $title = trim($title);
        $body = trim($body);
        if (mb_strlen($title) < 3 || mb_strlen($body) < 5) {
            throw new AdminActionException('العنوان والنص مطلوبان.');
        }
        $total = $this->count($audience, $actor);
        if ($total === 0) {
            throw new AdminActionException('لا يوجد مستلمون بهذه المعايير.');
        }
        if ($total > self::MAX_RECIPIENTS) {
            throw new AdminActionException('الجمهور كبير جداً (' . $total . '). ضيّق المعايير.');
        }

        $data = json_encode(['from' => 'admin', 'sender' => $actor->name], JSON_UNESCAPED_UNICODE);
        $now = now();
        $this->audienceQuery($audience, $actor)->select('id')->chunkById(500, function ($users) use ($title, $body, $data, $now) {
            $this->notifications->insertMany($users->map(fn ($u) => [
                'user_id' => $u->id,
                'type' => self::TYPE,
                'title' => $title,
                'body' => $body,
                'data' => $data,
                'created_at' => $now,
                'updated_at' => $now,
            ])->all());
        });

        $this->audit->log('notification.broadcast', null, after: [
            'audience' => $audience,
            'recipients' => $total,
            'title' => $title,
            'body' => mb_substr($body, 0, 300),
        ], permission: 'notifications.send', actor: $actor);

        return $total;
    }
}
