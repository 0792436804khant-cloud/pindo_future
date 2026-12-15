<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Support\Str;

class SessionRecording extends Model
{
    use HasFactory;

    protected $fillable = [
        'recording_code',
        'classroom_session_id',
        'cohort_id',
        'teacher_id',
        'title',
        'description',
        'video_storage_path',
        'storage_disk',
        'save_mode',
        'mime_type',
        'processing_status',
        'egress_id',
        'egress_status',
        'egress_error',
        'duration_seconds',
        'file_size_bytes',
        'is_published',
        'views_count',
        'retention_warned_at',
    ];

    public function isExternalUrl(): bool
    {
        return str_starts_with($this->video_storage_path, 'http://')
            || str_starts_with($this->video_storage_path, 'https://');
    }

    protected function casts(): array
    {
        return [
            'is_published' => 'boolean',
            'duration_seconds' => 'integer',
            'views_count' => 'integer',
            'file_size_bytes' => 'integer',
            'retention_warned_at' => 'datetime',
        ];
    }

    protected static function boot()
    {
        parent::boot();

        static::creating(function (SessionRecording $recording) {
            if (empty($recording->recording_code)) {
                $recording->recording_code = self::generateUniqueRecordingCode();
            }
        });
    }

    public static function generateUniqueRecordingCode(): string
    {
        do {
            $code = 'REC_' . strtoupper(Str::random(8));
        } while (self::where('recording_code', $code)->exists());

        return $code;
    }

    public function session(): BelongsTo
    {
        return $this->belongsTo(ClassroomSession::class, 'classroom_session_id');
    }

    public function cohort(): BelongsTo
    {
        return $this->belongsTo(StudyCohort::class, 'cohort_id');
    }

    public function teacher(): BelongsTo
    {
        return $this->belongsTo(User::class, 'teacher_id');
    }

    public function scopePublished(Builder $query): Builder
    {
        return $query->where('is_published', true);
    }

    /** Hides recordings LiveKit is still making, or failed to make: there is nothing to play yet. */
    public function scopeShownInLibrary(Builder $query): Builder
    {
        return $query->where(fn (Builder $q) => $q->whereNull('egress_id')
            ->orWhereIn('processing_status', ['processing', 'ready']));
    }
}
