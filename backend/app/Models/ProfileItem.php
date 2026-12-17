<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/** One entry of a public profile: a workplace, a student's result, a cohort schedule or a gallery file. */
class ProfileItem extends Model
{
    public const KIND_WORKPLACE = 'workplace';
    public const KIND_STUDENT_RESULT = 'student_result';
    public const KIND_COHORT_SCHEDULE = 'cohort_schedule';
    public const KIND_GALLERY = 'gallery';

    public const KINDS = [self::KIND_WORKPLACE, self::KIND_STUDENT_RESULT, self::KIND_COHORT_SCHEDULE, self::KIND_GALLERY];

    /** The most photos one entry can hold (a student's result with its certificate and ceremony). */
    public const MAX_PHOTOS = 6;

    protected $fillable = ['user_id', 'institution_id', 'kind', 'data', 'media_path', 'file_name', 'photo_paths', 'position'];

    protected function casts(): array
    {
        return ['data' => 'array', 'photo_paths' => 'array', 'position' => 'integer'];
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    public function institution(): BelongsTo
    {
        return $this->belongsTo(Institution::class);
    }
}
