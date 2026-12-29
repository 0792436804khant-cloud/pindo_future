<?php

namespace Tests\Feature;

use App\Models\ExamPaper;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class SiteWebTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        Role::firstOrCreate(['name' => Role::TEACHER], ['label' => 'Teacher']);
    }

    public function test_official_siteweb_home_renders_dz_education_content(): void
    {
        ExamPaper::create([
            'exam_code' => 'BAC-2024-SITE-TEST',
            'title' => 'بكالوريا 2024 - الرياضيات',
            'cycle' => 'bac',
            'stream' => 'experimental_sciences',
            'subject' => 'mathematics',
            'subject_name_ar' => 'الرياضيات',
            'year' => 2024,
            'duration_minutes' => 210,
            'coefficient' => 5,
            'is_published' => true,
        ]);

        $response = $this->get('/');
        $response->assertStatus(200);
        $response->assertSee('مستقبل التعليم في الجزائر');
        $response->assertSee('Future Generation of Education DZ');
        $response->assertSee('/app/');
        $response->assertSee('BAC-2024-SITE-TEST');

        // The live class modes shipped in the app are presented, and card payment is not promised.
        $response->assertSee('id="live"', false);
        $response->assertSee('السبورة الاحترافية');
        $response->assertSee('عرض الشاشة');
        $response->assertSee('إشعارات فورية');
        // Notifications arrive while the app is closed; on a computer the browser itself must be running.
        $response->assertSee('على الأندرويد والآيفون والمتصفح، حتى والتطبيق مغلق');
        $response->assertSee('على الحاسوب يكفي أن يبقى المتصفح نفسه مفتوحاً');
        $response->assertDontSee('الدفع بالبطاقة الذهبية لبريد الجزائر');
    }

    public function test_home_shows_the_animated_logo_and_the_app_screens_on_a_phone(): void
    {
        $html = $this->get('/')->assertOk()->assertSee('id="phone-showcase"', false)->getContent();

        $images = ['/images/pindo_logo_circle.webp', '/images/app/groups.webp', '/images/app/schedule.webp', '/images/app/teacher-account.webp'];
        foreach ($images as $image) {
            $this->assertStringContainsString('src="'.$image.'"', $html);
            $this->assertFileExists(public_path($image));
        }

        // Each button under the phone has a name in Arabic, English and French.
        foreach (['shot_groups', 'shot_schedule', 'shot_profile'] as $key) {
            $this->assertStringContainsString('data-i18n="'.$key.'"', $html);
            $this->assertSame(3, substr_count($html, $key.':'));
        }
    }

    public function test_download_page_explains_the_installation_and_home_leads_to_it(): void
    {
        $this->get('/')->assertOk()->assertSee('href="/download"', false)->assertDontSee('href="/download/android"', false);

        $this->mock(\App\Services\AndroidReleaseService::class)->shouldReceive('current')->andReturn(
            ['available' => true, 'version_code' => 32, 'version_name' => '1.0.31', 'size_mb' => 48.5, 'download_url' => ''],
            ['available' => false, 'version_code' => null, 'version_name' => null, 'size_mb' => null, 'download_url' => ''],
        );
        $this->get('/download')->assertOk()
            ->assertSee('href="/download/android"', false)
            ->assertSee('48.5 MB')
            ->assertSee('السماح من هذا المصدر')
            ->assertSee('package=com.android.chrome', false);
        $this->get('/download')->assertOk()->assertDontSee('href="/download/android"', false)->assertSee('قيد التجهيز');
    }

    public function test_privacy_policy_page_renders(): void
    {
        $this->get('/privacy')
            ->assertStatus(200)
            ->assertSee('سياسة الخصوصية');
    }

    public function test_teacher_showcase_renders_verified_teacher_and_handles_missing(): void
    {
        $this->get('/teacher/TCH_MISSING')
            ->assertStatus(200)
            ->assertSee('TCH_MISSING');

        $teacher = User::create([
            'name' => 'أستاذ الفيزياء الرسمي',
            'email' => 'phys.site@pindofuture.com',
            'password' => bcrypt('StrongPass123!'),
            'role' => Role::TEACHER,
            'teacher_id' => 'TCH_PHYS_01',
            'is_verified' => true,
            'verification_status' => 'verified',
        ]);

        StudyCohort::create([
            'teacher_id' => $teacher->id,
            'cohort_code' => 'COH_PHYS_BAC',
            'name' => 'فوج الفيزياء للبكالوريا',
            'subject' => 'العلوم الفيزيائية',
            'academic_level' => 'secondary',
            'monthly_price' => 3000,
            'is_active' => true,
        ]);

        $this->get('/teacher/TCH_PHYS_01')
            ->assertStatus(200)
            ->assertSee('أستاذ الفيزياء الرسمي')
            ->assertSee('فوج الفيزياء للبكالوريا');
    }
}
