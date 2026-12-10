<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class TeacherVisit extends Model
{
    public const PURPOSES = ['contract' => 'تعاقد', 'filming' => 'تصوير', 'other' => 'أخرى'];

    protected $fillable = ['teacher_id', 'staff_id', 'visited_on', 'purpose', 'outcome'];

    protected $casts = ['visited_on' => 'date'];

    public function teacher(): BelongsTo
    {
        return $this->belongsTo(User::class, 'teacher_id');
    }

    public function staff(): BelongsTo
    {
        return $this->belongsTo(User::class, 'staff_id');
    }
}
