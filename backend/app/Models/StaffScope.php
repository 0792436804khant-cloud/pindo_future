<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/** Optional limits of a staff member: only these wilayas / academic levels (null = all). */
class StaffScope extends Model
{
    protected $fillable = ['user_id', 'wilayas', 'academic_levels'];

    protected $casts = [
        'wilayas' => 'array',
        'academic_levels' => 'array',
    ];

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    /** @return list<int>|null */
    public function wilayaCodes(): ?array
    {
        $codes = array_values(array_filter(array_map('intval', $this->wilayas ?? [])));

        return $codes === [] ? null : $codes;
    }

    /** @return list<string>|null */
    public function levels(): ?array
    {
        $levels = array_values(array_filter(array_map('strval', $this->academic_levels ?? [])));

        return $levels === [] ? null : $levels;
    }
}
