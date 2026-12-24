<?php

namespace Tests\Feature\Control;

use App\Filament\Resources\MediaServers\Pages\CreateMediaServer;
use App\Filament\Resources\MediaServers\Pages\EditMediaServer;
use App\Filament\Resources\MediaServers\Pages\ListMediaServers;
use App\Models\AdminAuditLog;
use App\Models\ClassroomSession;
use App\Models\MediaServer;
use Filament\Actions\Testing\TestAction;
use Filament\Facades\Filament;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Http;
use Livewire\Livewire;
use Tests\TestCase;

/** Control center: the super admin adds media servers once; their secret never comes back out. */
class MediaServerPanelTest extends TestCase
{
    use ControlTestHelpers;
    use RefreshDatabase;

    private const SECRET = 'a-secret-of-more-than-thirty-two-characters';

    protected function setUp(): void
    {
        parent::setUp();
        $this->seedAccess();
        $this->actingAs($this->superAdmin());
        Filament::setCurrentPanel(Filament::getPanel('control'));
        Http::fake(['live1.test/*' => Http::response(['rooms' => []]), 'live2.test/*' => Http::response(['msg' => 'invalid token'], 401)]);
    }

    private function fields(array $extra = []): array
    {
        return $extra + ['name' => 'الخادم 1', 'capacity' => 130, 'url' => 'wss://live1.test', 'api_key' => 'APIlive1', 'api_secret' => self::SECRET, 'is_enabled' => true];
    }

    public function test_a_server_is_added_checked_and_audited_without_its_secret(): void
    {
        Livewire::test(CreateMediaServer::class)->fillForm($this->fields())->call('create')->assertHasNoFormErrors();

        $server = MediaServer::sole();
        $this->assertSame(MediaServer::STATUS_WORKING, $server->status());
        $this->assertNotNull($server->checked_at);
        $this->assertStringNotContainsString(self::SECRET, AdminAuditLog::where('action', 'media_server.created')->sole()->toJson());
        Livewire::test(ListMediaServers::class)->assertCanSeeTableRecords([$server])->assertSeeHtml('<b>0</b> من 130');
    }

    public function test_wrong_values_are_refused(): void
    {
        Livewire::test(CreateMediaServer::class)
            ->fillForm($this->fields(['url' => 'http://live1.test', 'capacity' => 0, 'api_secret' => 'short']))
            ->call('create')
            ->assertHasFormErrors(['url', 'capacity', 'api_secret']);
        $this->assertDatabaseCount('media_servers', 0);
    }

    public function test_a_server_refusing_our_keys_is_kept_but_gets_no_class(): void
    {
        Livewire::test(CreateMediaServer::class)->fillForm($this->fields(['url' => 'wss://live2.test']))->call('create')->assertHasNoFormErrors();

        $this->assertTrue(MediaServer::sole()->isFailing());
        $this->assertSame(0, MediaServer::available()->count());
    }

    public function test_editing_keeps_the_secret_and_never_shows_it(): void
    {
        $server = MediaServer::create($this->fields());

        Livewire::test(EditMediaServer::class, ['record' => $server->getRouteKey()])
            ->assertDontSee(self::SECRET)
            ->fillForm(['capacity' => 200])
            ->call('save')
            ->assertHasNoFormErrors();
        $this->assertSame(200, $server->fresh()->capacity);
        $this->assertSame(self::SECRET, $server->fresh()->api_secret);

        Livewire::test(EditMediaServer::class, ['record' => $server->getRouteKey()])
            ->fillForm(['api_secret' => str_repeat('n', 40)])->call('save');
        $this->assertSame(str_repeat('n', 40), $server->fresh()->api_secret);
        $this->assertStringNotContainsString(str_repeat('n', 40), AdminAuditLog::all()->toJson());
    }

    public function test_the_address_cannot_change_under_a_running_class(): void
    {
        $server = MediaServer::create($this->fields());
        $class = ClassroomSession::create(['user_id' => $this->makeUser('teacher')->id, 'title' => 'C', 'status' => 'active', 'started_at' => now()]);
        $class->forceFill(['media_server_id' => $server->id, 'media_seats' => 10])->save();

        Livewire::test(EditMediaServer::class, ['record' => $server->getRouteKey()])
            ->fillForm(['url' => 'wss://live3.test'])->call('save');
        $this->assertSame('wss://live1.test', $server->fresh()->url);
    }

    public function test_a_server_is_paused_and_put_back_from_the_list(): void
    {
        $server = MediaServer::create($this->fields());

        Livewire::test(ListMediaServers::class)->callAction(TestAction::make('toggle')->table($server));
        $this->assertFalse($server->fresh()->is_enabled);
        Livewire::test(ListMediaServers::class)->callAction(TestAction::make('toggle')->table($server));
        $this->assertTrue($server->fresh()->is_enabled);
        Livewire::test(ListMediaServers::class)->callAction(TestAction::make('test')->table($server))->assertNotified('الخادم يعمل.');
    }
}
