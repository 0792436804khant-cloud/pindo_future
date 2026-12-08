<?php

namespace Tests\Feature;

use App\Services\AndroidReleaseService;
use Illuminate\Support\Facades\File;
use Tests\TestCase;

class AppReleaseTest extends TestCase
{
    private string $directory;

    protected function setUp(): void
    {
        parent::setUp();
        // A throwaway folder, so the real APK in storage is never touched.
        $this->directory = sys_get_temp_dir().DIRECTORY_SEPARATOR.'pindo-release-'.uniqid();
        File::ensureDirectoryExists($this->directory);
        $this->app->instance(AndroidReleaseService::class, new AndroidReleaseService($this->directory));
    }

    protected function tearDown(): void
    {
        File::deleteDirectory($this->directory);
        parent::tearDown();
    }

    public function test_reports_no_release_when_no_apk_is_published(): void
    {
        $this->getJson('/api/v1/app/android-release')
            ->assertOk()
            ->assertJsonPath('data.available', false)
            ->assertJsonPath('data.version_code', null);
    }

    public function test_reports_the_published_apk_version(): void
    {
        File::put($this->directory.'/pindo-future.apk', str_repeat('x', 2048));
        File::put($this->directory.'/pindo-future.json', json_encode(['version_code' => 2, 'version_name' => '1.0.1']));

        $this->getJson('/api/v1/app/android-release')
            ->assertOk()
            ->assertHeader('Cache-Control', 'must-revalidate, no-cache, private')
            ->assertJsonPath('data.available', true)
            ->assertJsonPath('data.version_code', 2)
            ->assertJsonPath('data.version_name', '1.0.1')
            ->assertJsonPath('data.download_url', url('/download/android'));

        $this->get('/download/android')
            ->assertOk()
            ->assertDownload('PindoFuture-v1.0.1.apk');

        $this->get('/')->assertOk()->assertSee('v1.0.1');
    }

    public function test_ignores_unreadable_metadata(): void
    {
        File::put($this->directory.'/pindo-future.apk', 'x');
        File::put($this->directory.'/pindo-future.json', 'not json');

        $this->getJson('/api/v1/app/android-release')
            ->assertOk()
            ->assertJsonPath('data.available', true)
            ->assertJsonPath('data.version_code', null);
    }
}
