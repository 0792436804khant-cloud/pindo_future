<?php

namespace App\Models;

use Filament\Auth\MultiFactor\App\Contracts\HasAppAuthentication;
use Filament\Auth\MultiFactor\App\Contracts\HasAppAuthenticationRecovery;
use Filament\Models\Contracts\FilamentUser;
use Filament\Models\Contracts\HasName;

use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Relations\BelongsToMany;
use Illuminate\Foundation\Auth\User as Authenticatable;
use Illuminate\Notifications\Notifiable;
use Illuminate\Support\Collection;
use Illuminate\Support\Str;
use Laravel\Sanctum\HasApiTokens;

class User extends Authenticatable implements FilamentUser, HasAppAuthentication, HasAppAuthenticationRecovery, HasName
{
    use HasApiTokens, HasFactory, Notifiable;

    /**
     * The attributes that are mass assignable.
     *
     * @var list<string>
     */
    protected $fillable = [
        'name',
        'email',
        'phone',
        'password',
        'role', // 'admin', 'teacher', 'student', 'parent'
        'teacher_id', // unique ID for teacher deep links (e.g., TCH_123)
        'student_id', // unique ID for student verification & guardian linking (e.g., STU_ADA_2026)
        'teaching_levels',
        'teaching_years',
        'teaching_subjects',
        'wilaya',
        'academic_level',
        'stream',
        'guardian_link_code',
        'is_verified',
        'verification_status',
        'rejection_reason',
        'verified_at',
        'national_id_or_diploma',
        'diploma_preview_url',
        'commune_id',
    ];

    /**
     * The attributes that should be hidden for serialization.
     *
     * @var list<string>
     */
    protected $hidden = [
        'password',
        'remember_token',
        'two_factor_secret',
        'two_factor_recovery_codes',
        'guardian_link_code', // secret: whoever has it can follow the student
        'avatar_path', // the student's photo: only their own dashboard returns it
    ];

    /**
     * Get the attributes that should be cast.
     *
     * @return array<string, string>
     */
    protected function casts(): array
    {
        return [
            'email_verified_at' => 'datetime',
            'password' => 'hashed',
            'teaching_levels' => 'array',
            'teaching_years' => 'array',
            'teaching_subjects' => 'array',
            'wilaya' => 'integer',
            'is_verified' => 'boolean',
            'verified_at' => 'datetime',
            'suspended_at' => 'datetime',
            'last_active_at' => 'datetime',
            'two_factor_secret' => 'encrypted',
            'two_factor_recovery_codes' => 'encrypted:array',
            'two_factor_confirmed_at' => 'datetime',
            'commune_id' => 'integer',
        ];
    }

    /**
     * Boot model logic: auto-assign teacher_id if teacher, student_id and guardian_link_code if student.
     */
    protected static function boot()
    {
        parent::boot();

        // Deleting an account removes its uploads: chat files, receipts, and a teacher's cohort files.
        static::deleting(function (User $user) {
            $cleanup = app(\App\Services\MediaCleanupService::class);
            $cleanup->deleteAfterCommit($cleanup->filesOfUser($user));
        });

        static::creating(function (User $user) {
            if ($user->role === Role::TEACHER && empty($user->teacher_id)) {
                $user->teacher_id = 'TCH_' . strtoupper(Str::random(6));
            }

            if ($user->role === Role::STUDENT) {
                if (empty($user->student_id)) {
                    $user->student_id = 'STU_' . strtoupper(Str::random(6));
                }
                if (empty($user->guardian_link_code)) {
                    $user->guardian_link_code = self::newGuardianCode();
                }
            }
        });
    }

    /** Secret code a student gives to a guardian: 60 random bits, without look-alike characters. */
    public static function newGuardianCode(): string
    {
        $alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
        $groups = [];
        for ($g = 0; $g < 3; $g++) {
            $group = '';
            for ($i = 0; $i < 4; $i++) {
                $group .= $alphabet[random_int(0, strlen($alphabet) - 1)];
            }
            $groups[] = $group;
        }

        return 'PINDO-STU-' . implode('-', $groups);
    }

    /** The student with exactly this e-mail or student number (STU_...), as a teacher types it. */
    public static function findStudentByEmailOrNumber(?string $identifier): ?self
    {
        $identifier = mb_strtolower(trim((string) $identifier), 'UTF-8');

        return $identifier === '' ? null : static::where('role', Role::STUDENT)
            ->where(fn ($q) => $q->whereRaw('LOWER(student_id) = ?', [$identifier])->orWhereRaw('LOWER(email) = ?', [$identifier]))
            ->first();
    }

    /**
     * Roles relationship.
     */
    public function roles(): BelongsToMany
    {
        return $this->belongsToMany(Role::class, 'role_user');
    }

    /**
     * Classroom sessions hosted by this user.
     */
    public function classroomSessions(): \Illuminate\Database\Eloquent\Relations\HasMany
    {
        return $this->hasMany(ClassroomSession::class, 'user_id');
    }

    /**
     * Teacher platform configuration profile.
     */
    public function teacherPlatform(): \Illuminate\Database\Eloquent\Relations\HasOne
    {
        return $this->hasOne(TeacherPlatform::class, 'user_id');
    }

    /** What this teacher sent to be verified. */
    public function verificationFile(): \Illuminate\Database\Eloquent\Relations\HasOne
    {
        return $this->hasOne(TeacherVerification::class, 'teacher_id');
    }

    /**
     * Courses created and taught by this user (teacher).
     */
    public function taughtCourses(): \Illuminate\Database\Eloquent\Relations\HasMany
    {
        return $this->hasMany(Course::class, 'teacher_id');
    }

    /**
     * Study cohorts hosted by this teacher.
     */
    public function cohorts(): \Illuminate\Database\Eloquent\Relations\HasMany
    {
        return $this->hasMany(StudyCohort::class, 'teacher_id');
    }

    /** The language school or academy this institution account owns. */
    public function ownedInstitution(): \Illuminate\Database\Eloquent\Relations\HasOne
    {
        return $this->hasOne(Institution::class, 'owner_id');
    }

    /** This teacher's memberships in institutions (every status). */
    public function institutionMemberships(): \Illuminate\Database\Eloquent\Relations\HasMany
    {
        return $this->hasMany(InstitutionMember::class);
    }

    /** Institutions this teacher currently works with. */
    public function institutions(): \Illuminate\Database\Eloquent\Relations\BelongsToMany
    {
        return $this->belongsToMany(Institution::class, 'institution_members')
            ->withPivot(['role', 'status', 'joined_at'])
            ->wherePivot('status', InstitutionMember::STATUS_ACTIVE);
    }

    /**
     * Enrollments for this user (student).
     */
    public function enrollments(): \Illuminate\Database\Eloquent\Relations\HasMany
    {
        return $this->hasMany(Enrollment::class, 'user_id');
    }

    /**
     * Cohort memberships for this user (student).
     */
    public function cohortMemberships(): \Illuminate\Database\Eloquent\Relations\HasMany
    {
        return $this->hasMany(CohortMember::class, 'student_id');
    }

    /**
     * Cohorts this user is enrolled in (student).
     */
    public function enrolledCohorts(): BelongsToMany
    {
        return $this->belongsToMany(StudyCohort::class, 'cohort_members', 'student_id', 'cohort_id')
            ->withPivot(['status', 'joined_at'])
            ->withTimestamps();
    }

    /**
     * Courses this user is enrolled in (student).
     */
    public function enrolledCourses(): \Illuminate\Database\Eloquent\Relations\BelongsToMany
    {
        return $this->belongsToMany(Course::class, 'enrollments', 'user_id', 'course_id')
            ->withPivot(['status', 'enrolled_at', 'progress_percentage'])
            ->withTimestamps();
    }

    /**
     * Children linked to this user (for parent role).
     */
    public function children(): BelongsToMany
    {
        return $this->belongsToMany(User::class, 'parent_student', 'parent_id', 'student_id')
            ->withPivot(['relationship', 'status', 'linking_code', 'linked_at'])
            ->withTimestamps();
    }

    /**
     * Guardians linked to this user (for student role).
     */
    public function guardians(): BelongsToMany
    {
        return $this->belongsToMany(User::class, 'parent_student', 'student_id', 'parent_id')
            ->withPivot(['relationship', 'status', 'linking_code', 'linked_at'])
            ->withTimestamps();
    }

    /**
     * Guardian notes for this student.
     */
    public function guardianNotes(): \Illuminate\Database\Eloquent\Relations\HasMany
    {
        return $this->hasMany(GuardianNote::class, 'student_id');
    }

    /**
     * In-app notifications for this user.
     */
    public function appNotifications(): \Illuminate\Database\Eloquent\Relations\HasMany
    {
        return $this->hasMany(AppNotification::class, 'user_id');
    }

    /**
     * Orders made by this user (as student / purchaser).
     */
    public function orders(): \Illuminate\Database\Eloquent\Relations\HasMany
    {
        return $this->hasMany(Order::class);
    }

    /**
     * Exam simulations taken by this student.
     */
    public function examSimulations(): \Illuminate\Database\Eloquent\Relations\HasMany
    {
        return $this->hasMany(ExamSimulation::class, 'user_id');
    }

    /**
     * Earnings for courses taught by this user (as teacher).
     */
    public function teacherEarnings(): \Illuminate\Database\Eloquent\Relations\HasMany
    {
        return $this->hasMany(TeacherEarning::class, 'teacher_id');
    }

    /**
     * Payout requests created by this teacher.
     */
    public function teacherPayouts(): \Illuminate\Database\Eloquent\Relations\HasMany
    {
        return $this->hasMany(TeacherPayout::class, 'teacher_id');
    }

    /**
     * Get available net earnings balance for withdrawal.
     */
    public function getAvailableEarningsBalance(): float
    {
        return (float) $this->teacherEarnings()
            ->where('status', TeacherEarning::STATUS_AVAILABLE)
            ->sum('net_amount');
    }

    /**
     * Get deep link URL for teacher.
     */
    public function getDeepLinkUrlAttribute(): ?string
    {
        if (empty($this->teacher_id)) {
            return null;
        }

        $baseUrl = config('app.url', 'https://pindofuture.com');
        return "{$baseUrl}/teacher/{$this->teacher_id}";
    }

    /**
     * Check if user has a specific role.
     */
    public function hasRole(string|array $roles): bool
    {
        if (is_string($roles)) {
            return $this->role === $roles || $this->roles->contains('name', $roles);
        }

        return in_array($this->role, $roles) || $this->roles->whereIn('name', $roles)->isNotEmpty();
    }

    /**
     * Check if user has permission through assigned roles.
     */
    public function hasPermission(string $permission): bool
    {
        if ($this->hasRole(Role::ADMIN)) {
            return true; // Admins inherit full access
        }

        return $this->allPermissions()->contains('name', $permission);
    }

    /**
     * Retrieve all distinct permissions for this user.
     */
    public function allPermissions(): Collection
    {
        return $this->roles->loadMissing('permissions')
            ->flatMap(fn (Role $role) => $role->permissions)
            ->unique('id');
    }

    /**
     * Assign a role to the user and keep role column synchronized.
     */
    public function assignRole(Role|string $role): void
    {
        if (is_string($role)) {
            $roleModel = Role::where('name', $role)->firstOrFail();
        } else {
            $roleModel = $role;
        }

        $this->role = $roleModel->name;
        $this->save();

        $this->roles()->syncWithoutDetaching([$roleModel->id]);
    }

    /* ---------------------------------------------------------------------------------------
     | Admin control center: super admin, staff accounts, permissions, scope, two-factor.
     * ------------------------------------------------------------------------------------- */

    /** The platform owner (users.role = admin): every permission, including the super-only ones. */
    public function isSuperAdmin(): bool
    {
        return $this->role === Role::ADMIN;
    }

    /**
     * The account of an address. Phone keyboards capitalise the first letter, so another case is
     * accepted when it can only mean one account.
     */
    public static function findByEmail(string $email): ?self
    {
        $exact = self::where('email', $email)->first();
        if ($exact) {
            return $exact;
        }
        $same = self::whereRaw('lower(email) = ?', [mb_strtolower($email)])->limit(2)->get();

        return $same->count() === 1 ? $same->first() : null;
    }

    /** A staff account (users.role = staff) whose powers come only from its staff roles. */
    public function isStaff(): bool
    {
        return $this->role === Role::STAFF;
    }

    public function isSuspended(): bool
    {
        return $this->suspended_at !== null;
    }

    /** Can open the admin panel at all (what it can do there depends on permissions). */
    public function canAccessAdmin(): bool
    {
        if ($this->isSuspended()) {
            return false;
        }

        return $this->isSuperAdmin() || ($this->isStaff() && $this->adminPermissionNames() !== []);
    }

    public function staffRoles(): BelongsToMany
    {
        return $this->belongsToMany(Role::class, 'role_user')->where('roles.is_staff', true);
    }

    public function staffScope(): \Illuminate\Database\Eloquent\Relations\HasOne
    {
        return $this->hasOne(StaffScope::class);
    }

    public function commune(): \Illuminate\Database\Eloquent\Relations\BelongsTo
    {
        return $this->belongsTo(Commune::class);
    }

    public function adminNotes(): \Illuminate\Database\Eloquent\Relations\HasMany
    {
        return $this->hasMany(AdminUserNote::class)->latest();
    }

    /** @var list<string>|null */
    private ?array $adminPermissionCache = null;

    /**
     * Administrative permissions this account holds. Super admin: all of them. Staff: the union of
     * its staff roles, never a super-only one even if a role row was tampered with.
     *
     * @return list<string>
     */
    public function adminPermissionNames(): array
    {
        if ($this->adminPermissionCache !== null) {
            return $this->adminPermissionCache;
        }
        if ($this->isSuperAdmin()) {
            return $this->adminPermissionCache = array_keys(\App\Support\Admin\AdminAccessCatalog::PERMISSIONS);
        }
        if (! $this->isStaff() || $this->isSuspended()) {
            return $this->adminPermissionCache = [];
        }

        $names = $this->staffRoles()->with('permissions:id,name')->get()
            ->flatMap(fn (Role $role) => $role->permissions->pluck('name'))
            ->unique()
            ->reject(fn (string $name) => \App\Support\Admin\AdminAccessCatalog::isSuperOnly($name))
            ->values()
            ->all();

        return $this->adminPermissionCache = $names;
    }

    public function hasAdminPermission(string $permission): bool
    {
        return in_array($permission, $this->adminPermissionNames(), true);
    }

    public function forgetAdminPermissions(): void
    {
        $this->adminPermissionCache = null;
        $this->unsetRelation('staffRoles');
    }

    /** Wilayas this account is limited to, or null when it sees every wilaya. */
    public function scopedWilayas(): ?array
    {
        if ($this->isSuperAdmin()) {
            return null;
        }

        return $this->staffScope?->wilayaCodes();
    }

    /** Academic levels this account is limited to, or null when it sees every level. */
    public function scopedLevels(): ?array
    {
        if ($this->isSuperAdmin()) {
            return null;
        }

        return $this->staffScope?->levels();
    }

    public function hasTwoFactorEnabled(): bool
    {
        return filled($this->two_factor_secret) && $this->two_factor_confirmed_at !== null;
    }

    /* Filament: panel access + app (TOTP) two-factor authentication stored in our columns. */

    public function canAccessPanel(\Filament\Panel $panel): bool
    {
        return $this->canAccessAdmin();
    }

    public function getFilamentName(): string
    {
        return (string) $this->name;
    }

    public function getAppAuthenticationSecret(): ?string
    {
        return $this->two_factor_secret;
    }

    public function saveAppAuthenticationSecret(#[\SensitiveParameter] ?string $secret): void
    {
        $this->forceFill([
            'two_factor_secret' => $secret,
            'two_factor_confirmed_at' => $secret ? now() : null,
        ])->save();
    }

    public function getAppAuthenticationHolderName(): string
    {
        return (string) ($this->email ?: $this->phone ?: $this->name);
    }

    /** @return array<string>|null */
    public function getAppAuthenticationRecoveryCodes(): ?array
    {
        return $this->two_factor_recovery_codes;
    }

    /** @param array<string>|null $codes */
    public function saveAppAuthenticationRecoveryCodes(#[\SensitiveParameter] ?array $codes): void
    {
        $this->forceFill(['two_factor_recovery_codes' => $codes])->save();
    }
}
