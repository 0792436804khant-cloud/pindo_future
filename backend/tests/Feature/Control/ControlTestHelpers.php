<?php

namespace Tests\Feature\Control;

use App\Models\Role;
use App\Models\StaffScope;
use App\Models\User;
use Database\Seeders\AdminAccessSeeder;

/** Builds control-center accounts with two-factor already set up (mandatory in the panel). */
trait ControlTestHelpers
{
    protected function seedAccess(): void
    {
        foreach ([Role::ADMIN, Role::TEACHER, Role::STUDENT, Role::PARENT] as $name) {
            Role::firstOrCreate(['name' => $name], ['label' => ucfirst($name)]);
        }
        $this->seed(AdminAccessSeeder::class);
    }

    protected function superAdmin(array $attributes = []): User
    {
        return $this->withTwoFactor(User::create($attributes + [
            'name' => 'Super Admin',
            'email' => 'root@pindofuture.test',
            'password' => bcrypt('Secret-Pass-123'),
            'role' => Role::ADMIN,
        ]));
    }

    /** @param list<string> $roles staff role names */
    protected function staff(array $roles, ?array $wilayas = null, ?array $levels = null, string $email = 'staff@pindofuture.test'): User
    {
        $user = User::create([
            'name' => 'Staff ' . implode('+', $roles),
            'email' => $email,
            'password' => bcrypt('Secret-Pass-123'),
            'role' => Role::STAFF,
        ]);
        $user->roles()->sync(Role::whereIn('name', $roles)->pluck('id'));
        if ($wilayas !== null || $levels !== null) {
            StaffScope::create(['user_id' => $user->id, 'wilayas' => $wilayas, 'academic_levels' => $levels]);
        }

        return $this->withTwoFactor($user->fresh());
    }

    protected function withTwoFactor(User $user): User
    {
        $user->forceFill([
            'two_factor_secret' => 'JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP',
            'two_factor_confirmed_at' => now(),
            'two_factor_recovery_codes' => [bcrypt('AAAAA-BBBBB')],
        ])->save();

        return $user->fresh();
    }

    protected function makeUser(string $role, array $attributes = []): User
    {
        static $n = 0;
        $n++;

        return User::create($attributes + [
            'name' => ucfirst($role) . " {$n}",
            'email' => "{$role}{$n}@pindofuture.test",
            'password' => bcrypt('Secret-Pass-123'),
            'role' => $role,
        ]);
    }
}
