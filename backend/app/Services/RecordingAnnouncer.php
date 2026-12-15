<?php

namespace App\Services;

use App\Models\AppNotification;
use App\Models\CohortMember;
use App\Models\SessionRecording;

/**
 * Tells the students of a cohort library that a recording is ready to watch: clears their dashboard
 * caches and sends each of them a notification. Nothing happens for an unpublished recording.
 */
class RecordingAnnouncer
{
    public function __construct(private readonly CacheManagerService $cache) {}

    public function announce(SessionRecording $recording): void
    {
        if (! $recording->is_published || ! $recording->cohort_id) {
            return;
        }

        $studentIds = CohortMember::where('cohort_id', $recording->cohort_id)
            ->where('status', 'active')
            ->where('library_access', true)
            ->pluck('student_id')
            ->unique();

        foreach ($studentIds as $studentId) {
            $this->cache->invalidateStudent((int) $studentId);
            AppNotification::create([
                'user_id' => $studentId,
                'type' => AppNotification::TYPE_RECORDING_READY,
                'title' => 'تسجيل حصة جديد متاح في المكتبة 🎬',
                'body' => "تمت إضافة تسجيل \"{$recording->title}\" إلى مكتبة الفوج.",
                'data' => [
                    'recording_id' => $recording->id,
                    'recording_code' => $recording->recording_code,
                    'cohort_id' => $recording->cohort_id,
                ],
            ]);
        }
    }
}
