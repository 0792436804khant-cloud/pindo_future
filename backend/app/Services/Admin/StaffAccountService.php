<?php

namespace App\Services\Admin;

use App\Models\Permission;
use App\Models\Role;
use App\Models\StaffScope;
use App\Models\User;
use App\Support\Admin\AdminAccessCatalog;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Str;

/** Staff accounts and staff roles, managed by the super admin only. */
class StaffAccountService
{
    public function __construct(private readonly AuditLogger $audit) {}

    /** @return array{user: User, password: string} */
    public function create(array $data, User $actor): array
    {
        $this->assertSuper($actor);
        $password = Str::password(14, symbols: false);

        $user = DB::transaction(function () use ($data, $password) {
            $user = User::create([
                'name' => trim($data['name']),
                'email' => Str::lower(trim($data['email'])),
                'phone' => $data['phone'] ?? null,
                'password' => Hash::make($password),
                'role' => Role::STAFF,
            ]);
            $this->applyRolesAndScope($user, $data);

            return $user;
        });

        $this->audit->log('staff.created', $user, after: $this->snapshot($user), permission: 'roles.manage', actor: $actor);

        return ['user' => $user, 'password' => $password];
    }

    public function update(User $user, array $data, User $actor): User
    {
        $this->assertSuper($actor);
        if (! $user->isStaff()) {
            throw new AdminActionException('هذا ليس حساب موظف.');
        }
        $before = $this->snapshot($user);

        DB::transaction(function () use ($user, $data) {
            $user->forceFill([
                'name' => trim($data['name']),
                'email' => Str::lower(trim($data['email'])),
                'phone' => $data['phone'] ?? null,
            ])->save();
            $this->applyRolesAndScope($user, $data);
        });

        $after = $this->snapshot($user->fresh());
        if ($before !== $after) {
            $this->audit->log('staff.updated', $user, $before, $after, permission: 'roles.manage', actor: $actor);
        }

        return $user;
    }

    /** @param list<string> $permissions */
    public function saveRole(?Role $role, array $data, array $permissions, User $actor): Role
    {
        $this->assertSuper($actor);
        $permissions = array_values(array_filter($permissions, fn ($p) => AdminAccessCatalog::exists($p) && ! AdminAccessCatalog::isSuperOnly($p)));
        $before = $role ? ['label' => $role->label, 'permissions' => $role->permissions()->pluck('name')->sort()->values()->all()] : [];

        $role = DB::transaction(function () use ($role, $data, $permissions) {
            $role ??= new Role(['name' => Str::slug($data['name'], '_')]);
            $role->fill([
                'label' => $data['label'],
                'description' => $data['description'] ?? null,
                'is_staff' => true,
                'requires_scope' => (bool) ($data['requires_scope'] ?? false),
            ])->save();
            $role->permissions()->sync(Permission::whereIn('name', $permissions)->pluck('id'));

            return $role;
        });

        $after = ['label' => $role->label, 'permissions' => collect($permissions)->sort()->values()->all()];
        $this->audit->log($before === [] ? 'role.created' : 'role.updated', $role, $before, $after, permission: 'roles.manage', actor: $actor);

        return $role;
    }

    public function deleteRole(Role $role, User $actor): void
    {
        $this->assertSuper($actor);
        if (! $role->is_staff) {
            throw new AdminActionException('لا يمكن حذف أدوار النظام الأساسية.');
        }
        if ($role->users()->exists()) {
            throw new AdminActionException('هذا الدور مسند لموظفين. انزعه منهم أولاً.');
        }
        $snapshot = ['name' => $role->name, 'label' => $role->label];
        $role->permissions()->detach();
        $role->delete();
        $this->audit->log('role.deleted', null, $snapshot, [], permission: 'roles.manage', actor: $actor);
    }

    private function applyRolesAndScope(User $user, array $data): void
    {
        $roleIds = Role::staff()->whereIn('id', (array) ($data['staff_roles'] ?? []))->pluck('id');
        $user->roles()->sync($roleIds);

        $wilayas = array_values(array_map('intval', (array) ($data['scope_wilayas'] ?? [])));
        $levels = array_values(array_map('strval', (array) ($data['scope_levels'] ?? [])));
        $needsScope = Role::whereIn('id', $roleIds)->where('requires_scope', true)->exists();
        if ($needsScope && $wilayas === []) {
            throw new AdminActionException('دور «مشرف جهوي» يتطلب تحديد ولاية واحدة على الأقل.');
        }

        if ($wilayas === [] && $levels === []) {
            StaffScope::where('user_id', $user->id)->delete();
        } else {
            StaffScope::updateOrCreate(['user_id' => $user->id], [
                'wilayas' => $wilayas ?: null,
                'academic_levels' => $levels ?: null,
            ]);
        }
        $user->forgetAdminPermissions();
        $user->unsetRelation('staffScope');
    }

    private function snapshot(User $user): array
    {
        $user->loadMissing('staffScope');

        return [
            'name' => $user->name,
            'email' => $user->email,
            'roles' => $user->roles()->where('is_staff', true)->pluck('name')->sort()->values()->all(),
            'wilayas' => $user->staffScope?->wilayas,
            'levels' => $user->staffScope?->academic_levels,
        ];
    }

    private function assertSuper(User $actor): void
    {
        if (! $actor->isSuperAdmin()) {
            throw new AdminActionException('إدارة الموظفين والأدوار صلاحية المدير العام فقط.', 403);
        }
    }
}
