<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/** A teacher working with an institution. A teacher may belong to several institutions. */
class InstitutionMember extends Model
{
    public const ROLE_MANAGER = 'manager';
    public const ROLE_TEACHER = 'teacher';
    public const ROLES = [self::ROLE_MANAGER, self::ROLE_TEACHER];

    public const STATUS_INVITED = 'invited';
    public const STATUS_ACTIVE = 'active';
    public const STATUS_DECLINED = 'declined';
    public const STATUS_LEFT = 'left';
    public const STATUS_REMOVED = 'removed';

    protected $fillable = [
        'institution_id',
        'user_id',
        'role',
        'status',
        'invited_by',
        'invited_at',
        'joined_at',
        'ended_at',
    ];

    protected function casts(): array
    {
        return [
            'invited_at' => 'datetime',
            'joined_at' => 'datetime',
            'ended_at' => 'datetime',
        ];
    }

    public function institution(): BelongsTo
    {
        return $this->belongsTo(Institution::class);
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    public function inviter(): BelongsTo
    {
        return $this->belongsTo(User::class, 'invited_by');
    }

    public function isActive(): bool
    {
        return $this->status === self::STATUS_ACTIVE;
    }

    public function scopeActive(Builder $query): Builder
    {
        return $query->where('status', self::STATUS_ACTIVE);
    }
}
