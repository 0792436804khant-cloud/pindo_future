<?php

namespace Tests\Feature;

use App\Mail\PasswordResetCode;
use App\Models\User;
use Illuminate\Contracts\Queue\ShouldBeEncrypted;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\Client\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Mail;
use Tests\TestCase;

class PasswordResetTest extends TestCase
{
    use RefreshDatabase;

    private function user(string $email = 'amine@example.test', string $role = 'student'): User
    {
        return User::create(['name' => 'أمين', 'email' => $email, 'password' => Hash::make('old-password'), 'role' => $role]);
    }

    private function ask(string $email)
    {
        return $this->postJson('/api/v1/auth/password/forgot', ['email' => $email]);
    }

    private function sentCode(): string
    {
        return Mail::queued(PasswordResetCode::class)->last()->code;
    }

    private function change(string $email, string $code, string $password = 'new-password-1')
    {
        return $this->postJson('/api/v1/auth/password/reset', [
            'email' => $email, 'code' => $code, 'password' => $password, 'password_confirmation' => $password,
        ]);
    }

    public function test_the_code_changes_the_password_once_and_signs_out_every_device(): void
    {
        Mail::fake();
        $user = $this->user();
        $user->createToken('stolen phone');

        // A phone keyboard capitalised the first letter.
        $this->ask('Amine@example.test')->assertOk();
        Mail::assertQueued(PasswordResetCode::class, fn ($m) => $m->hasTo('amine@example.test') && $m->queue === 'high-priority');
        $code = $this->sentCode();
        $this->assertMatchesRegularExpression('/^[0-9]{6}$/', $code);
        $this->assertStringNotContainsString($code, (string) DB::table('password_reset_tokens')->value('token'));

        $this->change('Amine@example.test', $code)->assertOk();
        $this->assertSame(0, $user->tokens()->count());
        $this->postJson('/api/v1/auth/login', ['email' => 'amine@example.test', 'password' => 'old-password'])->assertStatus(422);
        $this->postJson('/api/v1/auth/login', ['email' => 'Amine@example.test', 'password' => 'new-password-1'])->assertOk();

        $this->change('amine@example.test', $code, 'other-password')->assertStatus(422);
    }

    public function test_an_unknown_address_gets_the_same_answer_and_no_mail(): void
    {
        Mail::fake();
        $this->user();
        $known = $this->ask('amine@example.test')->json();
        $this->assertSame($known, $this->ask('nobody@example.test')->assertOk()->json());
        Mail::assertQueuedCount(1);
    }

    public function test_administration_accounts_are_not_recovered_by_email(): void
    {
        Mail::fake();
        foreach (['admin', 'staff'] as $role) {
            $this->user("$role@example.test", $role);
            $this->ask("$role@example.test")->assertOk();
        }
        Mail::assertNothingQueued();
    }

    public function test_the_code_dies_after_five_wrong_tries_or_fifteen_minutes(): void
    {
        Mail::fake();
        $this->user();
        $this->ask('amine@example.test');
        $code = $this->sentCode();
        $wrong = $code === '000000' ? '111111' : '000000';
        for ($i = 0; $i < 5; $i++) {
            $this->change('amine@example.test', $wrong)->assertStatus(422);
        }
        $this->change('amine@example.test', $code)->assertStatus(422);

        $this->travel(2)->minutes();
        $this->ask('amine@example.test');
        $late = $this->sentCode();
        $this->travel(16)->minutes();
        $this->change('amine@example.test', $late)->assertStatus(422);
        $this->assertTrue(Hash::check('old-password', User::sole()->password));
    }

    public function test_codes_are_limited_per_account_and_the_code_of_one_account_does_not_open_another(): void
    {
        Mail::fake();
        $this->user();
        $this->user('sara@example.test');
        $this->ask('amine@example.test');
        $this->ask('amine@example.test');
        Mail::assertQueuedCount(1);
        $code = $this->sentCode();

        $this->ask('sara@example.test');
        if ($this->sentCode() !== $code) {
            $this->change('sara@example.test', $code)->assertStatus(422);
        }

        for ($i = 0; $i < 6; $i++) {
            $this->travel(61)->seconds();
            $this->ask('amine@example.test');
        }
        $this->assertCount(4, Mail::queued(PasswordResetCode::class, fn ($m) => $m->hasTo('amine@example.test')));
    }

    public function test_one_address_cannot_flood_the_mail_service(): void
    {
        Mail::fake();
        for ($i = 0; $i < 20; $i++) {
            $this->ask("x$i@example.test")->assertOk();
        }
        $this->ask('x21@example.test')->assertStatus(429)->assertJsonPath('message', 'طلبات كثيرة. انتظر 10 دقائق ثم حاول مرة أخرى.');
    }

    public function test_production_without_a_mail_key_says_so(): void
    {
        config(['mail.default' => 'log']);
        $this->app['env'] = 'production';
        $this->ask('amine@example.test')->assertStatus(503);
    }

    public function test_the_mail_leaves_through_the_resend_api(): void
    {
        config(['mail.default' => 'resend', 'services.resend.key' => 'test-key', 'mail.from' => ['address' => 'no-reply@pindofuture.com', 'name' => 'Pindo Future']]);
        Http::fake(['api.resend.com/*' => Http::response(['id' => '1'])]);
        $mail = new PasswordResetCode('أمين <b>', '123456');
        $this->assertInstanceOf(ShouldBeEncrypted::class, $mail);

        Mail::to('amine@example.test')->sendNow($mail);

        Http::assertSent(fn (Request $r) => $r->url() === 'https://api.resend.com/emails'
            && $r->hasHeader('Authorization', 'Bearer test-key')
            && $r['to'] === ['amine@example.test']
            && str_contains($r['from'], 'no-reply@pindofuture.com')
            && str_contains($r['html'], '123456') && str_contains($r['html'], '&lt;b&gt;')
            && str_contains($r['text'], '123456'));
    }
}
