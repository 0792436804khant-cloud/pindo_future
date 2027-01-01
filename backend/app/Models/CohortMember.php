<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Support\Carbon;

class CohortMember extends Model
{
    use HasFactory;

    protected $table = 'cohort_members';

    protected $fillable = [
        'cohort_id',
        'student_id',
        'status',
        'package_type',
        'price_paid_dzd',
        'live_access',
        'library_access',
        'library_access_since',
        'library_ends_at',
        'sessions_quota',
        'sessions_attended',
        'sessions_absent',
        'first_session_number',
        'last_session_number',
        'joined_at',
        'ends_at',
    ];

    protected $casts = [
        'price_paid_dzd' => 'float',
        'live_access' => 'boolean',
        'library_access' => 'boolean',
        'library_access_since' => 'datetime',
        'library_ends_at' => 'datetime',
        'sessions_quota' => 'integer',
        'sessions_attended' => 'integer',
        'sessions_absent' => 'integer',
        'live_since' => 'datetime',
        'first_session_number' => 'integer',
        'last_session_number' => 'integer',
        'joined_at' => 'datetime',
        'ends_at' => 'datetime',
    ];

    protected static function booted(): void
    {
        // Library access starts the moment it is granted (new member, approved receipt or an
        // upgrade from a live-only package). Earlier recordings of the cohort stay hidden.
        static::saving(function (CohortMember $member) {
            $hasLibrary = $member->library_access !== false;
            $justGranted = $member->exists && $member->isDirty('library_access') && $member->getOriginal('library_access') === false;

            if ($hasLibrary && ($member->library_access_since === null || $justGranted)) {
                $member->library_access_since = now();
            }

            // An absence counts only when the class was open to the student from its beginning.
            if (self::opensLive($member->getAttributes()) && ! ($member->exists && self::opensLive($member->getOriginal()))) {
                $member->live_since = now();
            }
            // A new count of used classes starts without the old absences.
            if ((int) $member->sessions_absent > (int) $member->sessions_attended) {
                $member->sessions_absent = (int) $member->sessions_attended;
            }
        });
    }

    /** Whether these values let the student into the next regular class. */
    private static function opensLive(array $values): bool
    {
        $quota = (int) ($values['sessions_quota'] ?? 8);
        $endsAt = $values['ends_at'] ?? null;

        return ($values['status'] ?? 'active') === 'active'
            && (bool) ($values['live_access'] ?? true)
            && ($endsAt === null || Carbon::parse($endsAt)->isFuture())
            && ($quota <= 0 || (int) ($values['sessions_attended'] ?? 0) < $quota);
    }

    /** Quota 0: classes are not counted down (a free cohort, where there is nothing to renew). */
    public function hasUnlimitedSessions(): bool
    {
        return $this->live_access !== false && $this->sessions_quota === 0;
    }

    /** Classes used up, and how many of them the student missed: "5 (غاب 2)". */
    public function usedLabel(): string
    {
        return $this->sessions_attended.($this->sessions_absent > 0 ? " (غاب {$this->sessions_absent})" : '');
    }

    /** The quota to show in the apps, which expect a number above what was attended. */
    public function shownQuota(int $perCycle = 8): int
    {
        return $this->hasUnlimitedSessions()
            ? (int) $this->sessions_attended + max(1, $perCycle)
            : (int) ($this->sessions_quota ?? $perCycle);
    }

    /** Adds sessions to the quota; without a limit there is nothing to add. */
    public function addSessions(int $sessions): static
    {
        if (! $this->hasUnlimitedSessions()) {
            $this->sessions_quota = (int) $this->sessions_quota + $sessions;
            $this->last_session_number = (int) $this->last_session_number + $sessions;
        }

        return $this;
    }

    public function hasEnded(): bool
    {
        return $this->ends_at !== null && $this->ends_at->isPast();
    }

    /** The library is part of the subscription and still paid for. */
    public function hasLibraryNow(): bool
    {
        return $this->library_access !== false
            && ! $this->hasEnded()
            && ($this->library_ends_at === null || $this->library_ends_at->isFuture());
    }

    /** First day whose recordings this member may watch (null when the package has no library). */
    public function libraryVisibleFrom(): ?Carbon
    {
        if ($this->library_access === false) {
            return null;
        }

        $since = $this->library_access_since ?? $this->joined_at ?? $this->created_at;

        return $since ? Carbon::parse($since)->startOfDay() : null;
    }

    /** A recording belongs to the member's library when its lesson took place on or after access began. */
    public function canWatchRecording(SessionRecording $recording): bool
    {
        $from = $this->libraryVisibleFrom();
        if ($from === null) {
            return false;
        }

        $lessonDate = $recording->session?->scheduled_at ?? $recording->created_at;

        return $lessonDate === null || Carbon::parse($lessonDate)->greaterThanOrEqualTo($from);
    }

    /**
     * Remaining included regular sessions before subscription renewal.
     */
    public function remainingSessions(): int
    {
        $quota = max(0, $this->shownQuota());
        $attended = max(0, (int) ($this->sessions_attended ?? 0));

        return max(0, $quota - $attended);
    }

    /**
     * Determine whether student still has quota left in current subscription cycle.
     */
    public function hasRemainingQuota(): bool
    {
        return $this->remainingSessions() > 0;
    }

    /**
     * Scope only active memberships where end date has not lapsed.
     */
    public function scopeActive($query)
    {
        return $query->where('status', 'active')
            ->where(function ($q) {
                $q->whereNull('ends_at')
                  ->orWhere('ends_at', '>', now());
            });
    }

    /**
     * Study cohort.
     */
    public function cohort(): BelongsTo
    {
        return $this->belongsTo(StudyCohort::class, 'cohort_id');
    }

    /**
     * Enrolled student.
     */
    public function student(): BelongsTo
    {
        return $this->belongsTo(User::class, 'student_id');
    }
}
