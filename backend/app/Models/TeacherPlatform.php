<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class TeacherPlatform extends Model
{
    use HasFactory;

    protected $fillable = [
        'user_id',
        'headline',
        'bio',
        'website_url',
        'settings',
    ];

    /** Settings never sent with the platform: payout details and stored file paths. */
    public const PRIVATE_SETTING_KEYS = ['payout_accounts', 'avatar_path', 'cover_path'];

    /** Settings that may be shown to anyone (payout details removed). */
    public static function publicSettings(?array $settings): array
    {
        return array_diff_key($settings ?? [], array_flip(self::PRIVATE_SETTING_KEYS));
    }

    /**
     * The platform is loaded with cohorts, courses and public teacher pages; its settings also
     * hold the teacher's CCP / bank details, which must never leave the server this way.
     */
    public function toArray(): array
    {
        $data = parent::toArray();
        if (isset($data['settings']) && is_array($data['settings'])) {
            $data['settings'] = self::publicSettings($data['settings']);
        }

        return $data;
    }

    protected function casts(): array
    {
        return [
            'settings' => 'array',
        ];
    }

    /**
     * Teacher / Host relationship.
     */
    public function teacher(): BelongsTo
    {
        return $this->belongsTo(User::class, 'user_id');
    }

    /**
     * Courses created by this teacher.
     */
    public function courses(): \Illuminate\Database\Eloquent\Relations\HasMany
    {
        return $this->hasMany(Course::class, 'teacher_id', 'user_id');
    }

    /**
     * Get platform deep link URL.
     */
    public function getDeepLinkUrlAttribute(): string
    {
        $baseUrl = config('app.url', 'https://pindofuture.com');
        $teacherId = $this->teacher?->teacher_id ?? 'TCH_UNKNOWN';

        return "{$baseUrl}/teacher/{$teacherId}";
    }
}
