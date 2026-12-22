<?php

namespace Tests\Feature;

use App\Models\Role;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class CustomDomainSeoTest extends TestCase
{
    use RefreshDatabase;

    private function useOfficialDomain(): void
    {
        config(['app.url' => 'https://pindofuture.com']);
    }

    private function teacher(array $attributes = []): User
    {
        static $n = 0;
        $n++;

        return User::create(array_merge([
            'name' => 'teacher' . $n,
            'email' => "teacher{$n}@example.test",
            'password' => 'Password123!',
            'role' => Role::TEACHER,
            'teacher_id' => 'T3000' . $n,
            'is_verified' => true,
        ], $attributes));
    }

    public function test_old_railway_site_pages_move_to_the_official_domain(): void
    {
        $this->useOfficialDomain();

        $this->get('https://pindofuture-production.up.railway.app/')
            ->assertStatus(301)->assertRedirect('https://pindofuture.com/');
        // The test client drops the trailing slash; real requests keep it (/app/ -> /app/).
        $this->get('https://pindofuture-production.up.railway.app/app/')
            ->assertStatus(301)->assertRedirect('https://pindofuture.com/app');
        $this->get('https://pindofuture-production.up.railway.app/teacher/T12345?ref=wa')
            ->assertStatus(301)->assertRedirect('https://pindofuture.com/teacher/T12345?ref=wa');
    }

    public function test_www_moves_to_the_bare_domain(): void
    {
        $this->useOfficialDomain();

        $this->get('https://www.pindofuture.com/privacy')
            ->assertStatus(301)->assertRedirect('https://pindofuture.com/privacy');
    }

    public function test_installed_apps_keep_using_the_old_address(): void
    {
        $this->useOfficialDomain();

        // API, health check and APK download stay where old apps expect them.
        $this->getJson('https://pindofuture-production.up.railway.app/api/v1/health')->assertOk();
        $this->assertNotSame(301, $this->get('https://pindofuture-production.up.railway.app/download/android')->getStatusCode());
        // Writes are never redirected (a 301 would turn a POST into a GET).
        $this->postJson('https://pindofuture-production.up.railway.app/api/v1/auth/login', [])
            ->assertStatus(422);
    }

    public function test_nothing_moves_while_app_url_is_not_a_custom_domain(): void
    {
        config(['app.url' => 'https://pindofuture-production.up.railway.app']);

        $this->get('https://pindofuture-production.up.railway.app/')->assertOk();
        $this->get('https://www.pindofuture.com/')->assertOk();
    }

    public function test_robots_txt_points_to_the_sitemap_and_hides_private_areas(): void
    {
        $this->useOfficialDomain();

        $body = $this->get('https://pindofuture.com/robots.txt')
            ->assertOk()
            ->assertHeader('Content-Type', 'text/plain; charset=UTF-8')
            ->getContent();

        $this->assertStringContainsString('Sitemap: https://pindofuture.com/sitemap.xml', $body);
        $this->assertStringContainsString('Disallow: /api/', $body);
        $this->assertStringContainsString('Disallow: /control', $body);
        $this->assertStringNotContainsString('Disallow: /teacher', $body);
    }

    public function test_sitemap_lists_the_site_and_only_verified_active_teachers(): void
    {
        $this->useOfficialDomain();
        $shown = $this->teacher(['teacher_id' => 'T10001']);
        $this->teacher(['teacher_id' => 'T10002', 'is_verified' => false]);
        $this->teacher(['teacher_id' => 'T10003'])->forceFill(['suspended_at' => now()])->save();
        User::create(['name' => 'student', 'email' => 'student@example.test', 'password' => 'Password123!', 'role' => Role::STUDENT]);

        $xml = $this->get('https://pindofuture.com/sitemap.xml')
            ->assertOk()
            ->assertHeader('Content-Type', 'application/xml; charset=UTF-8')
            ->getContent();

        $doc = simplexml_load_string($xml);
        $this->assertNotFalse($doc, 'sitemap must be valid XML');
        $locs = array_map('strval', $doc->xpath('//*[local-name()="loc"]'));

        $this->assertContains('https://pindofuture.com/', $locs);
        $this->assertContains('https://pindofuture.com/app/', $locs);
        $this->assertContains('https://pindofuture.com/teacher/' . $shown->teacher_id, $locs);
        $this->assertNotContains('https://pindofuture.com/teacher/T10002', $locs);
        $this->assertNotContains('https://pindofuture.com/teacher/T10003', $locs);
    }

    public function test_pages_carry_the_canonical_address_and_share_preview(): void
    {
        $this->useOfficialDomain();
        $teacher = $this->teacher(['teacher_id' => 'T20001', 'name' => 'أستاذ تجربة']);

        $this->get('https://pindofuture.com/')
            ->assertOk()
            ->assertSee('<link rel="canonical" href="https://pindofuture.com/">', false)
            ->assertSee('property="og:image" content="https://pindofuture.com/images/pindo_logo_full.png"', false)
            ->assertSee('"applicationCategory":"EducationalApplication"', false)
            ->assertDontSee('noindex', false);

        $this->get('https://pindofuture.com/teacher/T20001')
            ->assertOk()
            ->assertSee('<link rel="canonical" href="https://pindofuture.com/teacher/T20001">', false)
            ->assertSee('أستاذ تجربة | Pindo Future', false)
            ->assertDontSee('noindex', false);

        $this->get('https://pindofuture.com/teacher/UNKNOWN')
            ->assertSee('<meta name="robots" content="noindex">', false);
    }
}
