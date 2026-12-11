<?php

namespace Tests\Feature;

use App\Models\Order;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Storage;
use Tests\TestCase;

/** The public account deletion page required by Google Play (/account/delete). */
class AccountDeletionPageTest extends TestCase
{
    use RefreshDatabase;

    private function makeUser(string $role, string $email): User
    {
        return User::create([
            'name' => 'User '.$role,
            'email' => $email,
            'password' => bcrypt('Secret-Pass-123'),
            'role' => $role,
        ]);
    }

    public function test_page_explains_both_ways_to_delete(): void
    {
        $this->get('/account/delete')
            ->assertOk()
            ->assertSee('حذف حساب Pindo Future')
            ->assertSee('إعدادات الحساب')
            ->assertSee('ما الذي يُحذف؟');

        $this->get('/privacy')->assertOk()->assertSee('/account/delete', false);
    }

    public function test_student_deletes_account_with_email_and_password(): void
    {
        Storage::fake('public');
        $student = $this->makeUser(Role::STUDENT, 'student@pindofuture.test');
        $student->createToken('phone');
        $teacher = $this->makeUser(Role::TEACHER, 'teacher@pindofuture.test');
        $cohort = StudyCohort::create(['teacher_id' => $teacher->id, 'name' => 'فوج', 'subject' => 'الرياضيات', 'academic_level' => '3AS', 'included_sessions_count' => 4, 'is_active' => true, 'monthly_price' => 2000]);
        Storage::disk('public')->put('receipts/r1.jpg', 'image');
        Order::create(['order_number' => 'ORD-DEL', 'user_id' => $student->id, 'cohort_id' => $cohort->id, 'package_type' => 'live', 'amount' => 2000, 'currency' => 'DZD', 'status' => 'pending', 'payment_method' => 'baridimob', 'receipt_image_path' => 'receipts/r1.jpg']);

        $this->post('/account/delete', [
            'email' => 'student@pindofuture.test',
            'password' => 'Secret-Pass-123',
            'confirm' => '1',
        ])->assertOk()->assertSee('تم حذف حسابك نهائياً');

        $this->assertDatabaseMissing('users', ['id' => $student->id]);
        $this->assertDatabaseMissing('orders', ['order_number' => 'ORD-DEL']);
        $this->assertDatabaseMissing('personal_access_tokens', ['tokenable_id' => $student->id]);
        Storage::disk('public')->assertMissing('receipts/r1.jpg');
        $this->assertDatabaseHas('users', ['id' => $teacher->id]);
    }

    public function test_wrong_password_or_missing_confirmation_keeps_the_account(): void
    {
        $student = $this->makeUser(Role::STUDENT, 'student@pindofuture.test');

        $this->from('/account/delete')->post('/account/delete', [
            'email' => 'student@pindofuture.test',
            'password' => 'wrong-password',
            'confirm' => '1',
        ])->assertRedirect('/account/delete')->assertSessionHasErrors('email');

        $this->from('/account/delete')->post('/account/delete', [
            'email' => 'student@pindofuture.test',
            'password' => 'Secret-Pass-123',
        ])->assertRedirect('/account/delete')->assertSessionHasErrors('confirm');

        $this->assertDatabaseHas('users', ['id' => $student->id]);
    }

    public function test_repeated_wrong_passwords_are_locked_out(): void
    {
        $student = $this->makeUser(Role::STUDENT, 'student@pindofuture.test');
        $attempt = fn (string $password) => $this->from('/account/delete')->post('/account/delete', [
            'email' => 'student@pindofuture.test',
            'password' => $password,
            'confirm' => '1',
        ]);

        for ($i = 0; $i < 5; $i++) {
            $attempt('wrong-password');
        }
        $attempt('Secret-Pass-123')->assertSessionHasErrors('email');

        $this->assertDatabaseHas('users', ['id' => $student->id]);
    }

    public function test_administration_accounts_cannot_be_deleted_from_page_or_app(): void
    {
        foreach ([Role::ADMIN => 'root@pindofuture.test', Role::STAFF => 'staff@pindofuture.test'] as $role => $email) {
            $user = $this->makeUser($role, $email);

            $this->from('/account/delete')->post('/account/delete', [
                'email' => $email,
                'password' => 'Secret-Pass-123',
                'confirm' => '1',
            ])->assertSessionHasErrors('email');

            $token = $user->createToken('device')->plainTextToken;
            $this->withHeader('Authorization', 'Bearer '.$token)
                ->deleteJson('/api/v1/auth/account')
                ->assertStatus(403);

            $this->assertDatabaseHas('users', ['id' => $user->id]);
        }
    }
}
