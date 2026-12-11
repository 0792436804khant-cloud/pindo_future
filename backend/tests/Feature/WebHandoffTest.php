<?php

namespace Tests\Feature;

use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\User;
use App\Models\WebHandoffCode;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Carbon;
use Tests\TestCase;

/** The Play app hands a signed-in student over to the web app to finish a subscription. */
class WebHandoffTest extends TestCase
{
    use RefreshDatabase;

    private function intent(array $overrides = []): array
    {
        $teacher = User::create(['name' => 'T', 'email' => 't@pindofuture.test', 'password' => bcrypt('x'), 'role' => Role::TEACHER]);
        $cohort = StudyCohort::create(['teacher_id' => $teacher->id, 'name' => 'فوج الرياضيات', 'subject' => 'الرياضيات', 'academic_level' => '3AS', 'is_active' => true, 'monthly_price' => 2000]);

        return array_merge([
            'cohort_id' => $cohort->id, 'cohort_name' => 'فوج الرياضيات', 'teacher_name' => 'T', 'subject' => 'الرياضيات',
            'package_name' => 'الباقة المتكاملة', 'package_type' => 'full_bundle', 'price_dzd' => 2000,
        ], $overrides);
    }

    private function student(): User
    {
        return User::create(['name' => 'S', 'email' => 's@pindofuture.test', 'password' => bcrypt('x'), 'role' => Role::STUDENT]);
    }

    public function test_code_signs_the_student_in_once_and_carries_the_chosen_subscription(): void
    {
        $student = $this->student();
        $intent = $this->intent();

        $issued = $this->actingAs($student, 'sanctum')->postJson('/api/v1/auth/web-handoff', $intent)
            ->assertOk()->assertJsonPath('review_eta_hours', 24);
        $code = $issued->json('code');
        $this->assertSame(48, strlen($code));
        $this->assertNull(WebHandoffCode::where('code_hash', $code)->first(), 'the plain code is never stored');

        app('auth')->forgetGuards();
        $res = $this->postJson('/api/v1/auth/web-handoff/exchange', ['code' => $code])->assertOk();
        $this->assertSame($student->id, $res->json('user.id'));
        $this->assertSame($intent['cohort_id'], $res->json('intent.cohort_id'));
        $this->assertSame('full_bundle', $res->json('intent.package_type'));

        $this->withToken($res->json('token'))->getJson('/api/v1/auth/me')->assertOk();

        app('auth')->forgetGuards();
        $this->postJson('/api/v1/auth/web-handoff/exchange', ['code' => $code])->assertForbidden();
    }

    public function test_code_expires_after_five_minutes(): void
    {
        $code = $this->actingAs($this->student(), 'sanctum')->postJson('/api/v1/auth/web-handoff', $this->intent())->json('code');

        Carbon::setTestNow(now()->addMinutes(6));
        app('auth')->forgetGuards();
        $this->postJson('/api/v1/auth/web-handoff/exchange', ['code' => $code])->assertForbidden();
        Carbon::setTestNow();
    }

    public function test_teachers_cannot_hand_off_and_requests_are_validated(): void
    {
        $intent = $this->intent();
        $teacher = User::where('role', Role::TEACHER)->first();

        $this->actingAs($teacher, 'sanctum')->postJson('/api/v1/auth/web-handoff', $intent)->assertForbidden();
        $this->actingAs($this->student(), 'sanctum')->postJson('/api/v1/auth/web-handoff', ['cohort_id' => 999999])
            ->assertUnprocessable();
        $this->postJson('/api/v1/auth/web-handoff/exchange', ['code' => str_repeat('x', 48)])->assertForbidden();
    }
}
