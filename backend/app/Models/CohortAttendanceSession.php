<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;

class CohortAttendanceSession extends Model
{
    protected $fillable = [
        'cohort_id',
        'classroom_session_id',
        'month_key',
        'label',
        'session_number',
        'session_category',
        'extra_price_dzd',
        'session_date',
        'scheduled_at',
    ];

    protected $casts = [
        'session_date' => 'date',
        'scheduled_at' => 'datetime',
        'session_number' => 'integer',
        'extra_price_dzd' => 'float',
    ];

    public function cohort(): BelongsTo
    {
        return $this->belongsTo(StudyCohort::class, 'cohort_id');
    }

    public function classroomSession(): BelongsTo
    {
        return $this->belongsTo(ClassroomSession::class, 'classroom_session_id');
    }

    public function records(): HasMany
    {
        return $this->hasMany(CohortAttendanceRecord::class, 'attendance_session_id');
    }
}
