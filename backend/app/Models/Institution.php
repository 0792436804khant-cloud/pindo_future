<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\BelongsToMany;
use Illuminate\Database\Eloquent\Relations\HasMany;
use App\Support\TeachingTracks;
use Illuminate\Support\Str;

/**
 * A language school or an academy that teaches online through Pindo Future. Its owner account
 * (type `institution`) manages its teachers; the money of its cohorts goes to it.
 */
class Institution extends Model
{
    public const TYPE_LANGUAGE_SCHOOL = 'language_school';
    public const TYPE_ACADEMY = 'academy';
    public const TYPES = [self::TYPE_LANGUAGE_SCHOOL, self::TYPE_ACADEMY];

    public const STATUS_PENDING = 'pending';
    public const STATUS_APPROVED = 'approved';
    public const STATUS_REJECTED = 'rejected';
    public const STATUS_SUSPENDED = 'suspended';

    protected $fillable = [
        'owner_id',
        'type',
        'name',
        'slug',
        'description',
        'headline',
        'specialties',
        'years_of_experience',
        'address',
        'cover_path',
        'website_url',
        'facebook_url',
        'instagram_url',
        'youtube_url',
        'telegram_url',
        'wilaya',
        'city',
        'phone',
        'logo_path',
        'id_document_path',
        'status',
        'reviewed_by',
        'reviewed_at',
        'review_note',
    ];

    /** The owner's ID card is only shown to reviewers through a signed route, never in JSON. */
    protected $hidden = ['id_document_path'];

    protected function casts(): array
    {
        return [
            'wilaya' => 'integer',
            'specialties' => 'array',
            'reviewed_at' => 'datetime',
        ];
    }

    protected static function booted(): void
    {
        static::creating(function (Institution $institution) {
            if (blank($institution->slug)) {
                $base = Str::slug($institution->name) ?: 'institution';
                $slug = $base;
                for ($i = 2; static::where('slug', $slug)->exists(); $i++) {
                    $slug = "{$base}-{$i}";
                }
                $institution->slug = $slug;
            }
        });
    }

    /** The track its cohorts and courses belong to. */
    public function track(): string
    {
        return $this->type === self::TYPE_ACADEMY ? TeachingTracks::ACADEMY : TeachingTracks::LANGUAGES;
    }

    public function isApproved(): bool
    {
        return $this->status === self::STATUS_APPROVED;
    }

    public function owner(): BelongsTo
    {
        return $this->belongsTo(User::class, 'owner_id');
    }

    public function reviewer(): BelongsTo
    {
        return $this->belongsTo(User::class, 'reviewed_by');
    }

    public function members(): HasMany
    {
        return $this->hasMany(InstitutionMember::class);
    }

    /** Teachers currently working with the institution (managers included). */
    public function teachers(): BelongsToMany
    {
        return $this->belongsToMany(User::class, 'institution_members')
            ->withPivot(['role', 'status', 'joined_at'])
            ->wherePivot('status', InstitutionMember::STATUS_ACTIVE);
    }

    public function cohorts(): HasMany
    {
        return $this->hasMany(StudyCohort::class);
    }

    public function courses(): HasMany
    {
        return $this->hasMany(Course::class);
    }

    public function scopeApproved(Builder $query): Builder
    {
        return $query->where('status', self::STATUS_APPROVED);
    }
}
