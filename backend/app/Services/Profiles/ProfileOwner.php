<?php

namespace App\Services\Profiles;

use App\Models\Institution;
use App\Models\Role;
use App\Models\User;
use Illuminate\Database\Eloquent\Builder;

/**
 * Whose showcase a request edits: a teacher's own, or the institution of its owner.
 * Every story and item is read and written through this scope, so nobody touches another's.
 */
final class ProfileOwner
{
    private function __construct(
        public readonly User $user,
        public readonly ?Institution $institution,
    ) {}

    public static function teacher(User $teacher): self
    {
        return new self($teacher, null);
    }

    public static function institution(Institution $institution): self
    {
        $institution->loadMissing('owner');

        return new self($institution->owner, $institution);
    }

    /** The showcase the signed-in user may edit. */
    public static function forUser(User $user): self
    {
        if ($user->role === Role::TEACHER) {
            return self::teacher($user);
        }
        if ($user->role === Role::INSTITUTION) {
            $institution = $user->ownedInstitution;
            if ($institution === null) {
                throw new ProfileException('لم نجد المؤسسة المرتبطة بهذا الحساب.', 404);
            }
            if ($institution->status === Institution::STATUS_SUSPENDED) {
                throw new ProfileException('المؤسسة موقوفة من الإدارة، فلا يمكن تعديل واجهتها الآن.', 403);
            }

            return new self($user, $institution);
        }

        throw new ProfileException('الواجهة العامة متاحة للأساتذة والمؤسسات فقط.', 403);
    }

    public function isInstitution(): bool
    {
        return $this->institution !== null;
    }

    /** @param Builder<\Illuminate\Database\Eloquent\Model> $query */
    public function scope(Builder $query): Builder
    {
        $query->where('user_id', $this->user->id);

        return $this->institution
            ? $query->where('institution_id', $this->institution->id)
            : $query->whereNull('institution_id');
    }

    /** @return array{user_id:int, institution_id:int|null} */
    public function attributes(): array
    {
        return ['user_id' => $this->user->id, 'institution_id' => $this->institution?->id];
    }

    /** Folder on the public disk for this showcase's files. */
    public function folder(): string
    {
        return 'profile_media/' . ($this->institution ? 'i' . $this->institution->id : 'u' . $this->user->id);
    }
}
