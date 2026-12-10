<?php

namespace Database\Seeders;

use App\Models\Permission;
use App\Models\Role;
use App\Support\Admin\AdminAccessCatalog;
use Illuminate\Database\Seeder;

/**
 * Administrative permissions + the default staff roles. Safe on every deploy: permissions are
 * upserted from the catalog; a staff role is only filled with its default permissions when it is
 * first created, so changes the super admin makes from the panel are never overwritten.
 */
class AdminAccessSeeder extends Seeder
{
    public function run(): void
    {
        $ids = [];
        foreach (AdminAccessCatalog::PERMISSIONS as $name => [$group, $label]) {
            $permission = Permission::updateOrCreate(
                ['name' => $name],
                ['label' => $label, 'group' => $group, 'is_super_only' => AdminAccessCatalog::isSuperOnly($name)]
            );
            $ids[$name] = $permission->id;
        }

        foreach (AdminAccessCatalog::ROLES as $name => $definition) {
            $role = Role::firstOrNew(['name' => $name]);
            $isNew = ! $role->exists;
            $role->fill([
                'label' => $role->label ?: $definition['label'],
                'description' => $role->description ?: $definition['description'],
                'is_staff' => true,
                'requires_scope' => $isNew ? $definition['requires_scope'] : $role->requires_scope,
            ])->save();

            if ($isNew) {
                $role->permissions()->sync(array_values(array_intersect_key($ids, array_flip($definition['permissions']))));
            }
        }

        // A super-only permission can never stay attached to a staff role.
        $superOnly = array_values(array_intersect_key($ids, array_flip(AdminAccessCatalog::SUPER_ONLY)));
        Role::staff()->each(fn (Role $role) => $role->permissions()->detach($superOnly));
    }
}
