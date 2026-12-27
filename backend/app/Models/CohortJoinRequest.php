<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/** A student asks to enter a free cohort; its teacher or institution answers. */
class CohortJoinRequest extends Model
{
    public const PENDING = 'pending';
    public const ACCEPTED = 'accepted';
    public const REJECTED = 'rejected';
    public const WITHDRAWN = 'withdrawn';

    protected $fillable = ['cohort_id', 'student_id', 'package_type', 'message', 'status', 'reason', 'decided_by', 'decided_at'];

    protected $casts = ['decided_at' => 'datetime'];

    public function cohort(): BelongsTo
    {
        return $this->belongsTo(StudyCohort::class, 'cohort_id');
    }

    public function student(): BelongsTo
    {
        return $this->belongsTo(User::class, 'student_id');
    }
}
