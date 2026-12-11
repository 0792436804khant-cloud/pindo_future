<?php

namespace Tests\Feature\Control;

use App\Filament\Pages\DatabaseBackups;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\Admin\DatabaseBackupService;
use Filament\Facades\Filament;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\File;
use Illuminate\Support\Str;
use Livewire\Livewire;
use Tests\TestCase;

/** Free daily database backups: written, kept private, downloadable by the super admin, restorable. */
class DatabaseBackupTest extends TestCase
{
    use ControlTestHelpers;
    use RefreshDatabase;

    private string $dir;

    protected function setUp(): void
    {
        parent::setUp();
        $this->dir = storage_path('framework/testing/backups_' . Str::random(6));
        $this->app->instance(DatabaseBackupService::class, new DatabaseBackupService($this->dir));
    }

    protected function tearDown(): void
    {
        File::deleteDirectory($this->dir);
        parent::tearDown();
    }

    private function seedSomeData(): User
    {
        $teacher = User::create(['name' => 'أستاذ الرياضيات', 'email' => 't@pindofuture.test', 'password' => bcrypt('x'), 'role' => Role::TEACHER]);
        StudyCohort::create(['teacher_id' => $teacher->id, 'name' => 'فوج الرياضيات', 'subject' => 'الرياضيات', 'academic_level' => '3AS', 'is_active' => true, 'monthly_price' => 2000]);

        return $teacher;
    }

    public function test_backup_then_restore_brings_back_lost_data(): void
    {
        $teacher = $this->seedSomeData();
        $backups = app(DatabaseBackupService::class);

        $result = $backups->create();
        $this->assertFileExists($result['path']);
        $this->assertSame(1, $result['tables']['study_cohorts']);

        // Disaster: data is lost or damaged.
        DB::table('study_cohorts')->delete();
        User::whereKey($teacher->id)->update(['name' => 'تالف']);

        $restored = $backups->restore($result['path']);
        $this->assertSame(1, $restored['study_cohorts']);
        $this->assertSame('فوج الرياضيات', DB::table('study_cohorts')->value('name'));
        $this->assertSame('أستاذ الرياضيات', $teacher->fresh()->name);
        $this->assertTrue(password_verify('x', $teacher->fresh()->password), 'passwords survive the round trip');
    }

    public function test_only_the_last_seven_backups_are_kept_and_due_check_works(): void
    {
        $backups = app(DatabaseBackupService::class);
        $this->assertTrue($backups->isDue());

        for ($i = 0; $i < 9; $i++) {
            $backups->create();
        }
        $this->assertCount(DatabaseBackupService::KEEP, $backups->list());
        $this->assertFalse($backups->isDue());

        $this->artisan('pindo:backup-database --if-due')->expectsOutput('A recent backup already exists.')->assertSuccessful();
    }

    public function test_command_writes_a_backup(): void
    {
        $this->seedSomeData();
        $this->artisan('pindo:backup-database')->assertSuccessful();
        $this->assertCount(1, app(DatabaseBackupService::class)->list());
    }

    public function test_file_names_cannot_escape_the_backup_folder(): void
    {
        $backups = app(DatabaseBackupService::class);
        $name = $backups->create()['name'];

        $this->assertNotNull($backups->find($name));
        $this->assertNull($backups->find('../.env'));
        $this->assertNull($backups->find('pindo-db-20261211-020000.jsonl.gz/../../x'));
    }

    public function test_super_admin_lists_takes_and_downloads_backups_and_it_is_audited(): void
    {
        $this->seedAccess();
        $admin = $this->superAdmin();
        $this->actingAs($admin);
        Filament::setCurrentPanel(Filament::getPanel('control'));

        $this->get('/control/backups')->assertOk()->assertSee('لا توجد نسخ بعد');

        Livewire::test(DatabaseBackups::class)->call('backupNow');
        $name = app(DatabaseBackupService::class)->list()[0]['name'];
        $this->assertDatabaseHas('admin_audit_logs', ['action' => 'backups.created', 'actor_id' => $admin->id]);

        $this->get('/control/backups')->assertOk()->assertSee($name);

        Livewire::test(DatabaseBackups::class)->call('download', $name)->assertFileDownloaded($name);
        $this->assertDatabaseHas('admin_audit_logs', ['action' => 'backups.downloaded', 'actor_id' => $admin->id]);
    }

    public function test_staff_cannot_reach_backups(): void
    {
        $this->seedAccess();
        $finance = $this->staff(['finance']);

        $this->assertSame(403, $this->actingAs($finance)->get('/control/backups')->status());
    }
}
