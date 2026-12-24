<?php

namespace Tests\Feature\Control;

use App\Filament\Resources\MediaServers\Pages\ListMediaServers;
use App\Filament\Resources\MediaServers\Widgets\MediaServerBalance;
use App\Filament\Resources\MediaServers\Widgets\MediaServerHistoryChart;
use App\Filament\Resources\MediaServers\Widgets\RunningClasses;
use App\Models\ClassroomSession;
use App\Models\LiveAlert;
use App\Models\MediaServer;
use App\Models\MediaServerDailyStat;
use App\Services\Admin\LiveOpsService;
use App\Services\Admin\PlatformSettings;
use App\Services\Streaming\MediaServerStats;
use Filament\Facades\Filament;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Http;
use Livewire\Livewire;
use Tests\TestCase;

/** Control center: the balance of the media servers, their history, and the warning before they are full. */
class MediaServerStatsTest extends TestCase
{
    use ControlTestHelpers;
    use RefreshDatabase;

    private int $online = 0;

    private bool $stopped = false;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seedAccess();
        $this->travelTo(now('Africa/Algiers')->setTime(18, 0));
        Http::fake(fn () => $this->stopped
            ? Http::response('', 500)
            : Http::response(['rooms' => [['name' => 'x', 'numParticipants' => $this->online]]]));
    }

    private function server(int $n, int $capacity = 100): MediaServer
    {
        return MediaServer::create([
            'name' => "الخادم {$n}", 'url' => "wss://live{$n}.test", 'api_key' => "K{$n}", 'api_secret' => str_repeat('s', 40), 'capacity' => $capacity,
        ])->refresh();
    }

    private function running(?MediaServer $server, int $seats, int $online = 0): ClassroomSession
    {
        $class = ClassroomSession::create(['user_id' => $this->makeUser('teacher')->id, 'title' => "حصة {$seats}", 'status' => 'active', 'started_at' => now()]);
        $class->forceFill(['media_server_id' => $server?->id, 'media_seats' => $seats, 'media_assigned_at' => now(), 'live_participants_count' => $online])->save();

        return $class;
    }

    private function scan(): void
    {
        $this->artisan('pindo:scan-live-alerts')->assertSuccessful();
    }

    private function nearFull()
    {
        return LiveAlert::open()->where('type', LiveAlert::SERVERS_NEAR_FULL);
    }

    public function test_the_balance_counts_only_servers_that_take_classes(): void
    {
        $one = $this->server(1);
        $this->server(2, 50);
        $this->server(3)->update(['is_enabled' => false]);
        $this->server(4)->forceFill(['failing_since' => now()])->save();
        $this->running($one, 70);
        $this->running(null, 500); // on the default server

        $this->assertSame(
            ['servers' => 2, 'capacity' => 150, 'reserved' => 70, 'free' => 80, 'percent' => 46, 'largest_free' => 50],
            app(MediaServerStats::class)->balance(),
        );
    }

    public function test_a_warning_comes_before_the_servers_are_full_and_leaves_when_there_is_room(): void
    {
        $one = $this->server(1);
        $this->running($one, 79);
        $this->scan();
        $this->assertSame(0, $this->nearFull()->count());

        $more = $this->running($one, 1);
        $this->scan();
        $alert = $this->nearFull()->sole();
        $this->assertSame('warning', $alert->severity);
        $this->assertStringContainsString('80 من 100', $alert->message);

        // Fuller: the same alert is brought up to date, not repeated.
        $last = $this->running($one, 20);
        $this->scan();
        $this->assertSame('critical', $this->nearFull()->sole()->severity);
        $this->assertStringContainsString('تحتاج إلى خادم جديد', $this->nearFull()->sole()->message);

        $more->end();
        $last->end();
        $this->scan();
        $this->assertSame(0, $this->nearFull()->count());
    }

    public function test_the_alert_level_is_a_setting_and_a_closed_alert_stays_quiet_for_an_hour(): void
    {
        $admin = $this->superAdmin();
        app(PlatformSettings::class)->set(MediaServerStats::NEAR_FULL_SETTING, 50, $admin);
        $this->running($this->server(1), 60);
        $this->scan();

        app(LiveOpsService::class)->resolveAlert($this->nearFull()->sole(), $admin);
        $this->travel(5)->minutes();
        $this->scan();
        $this->assertSame(0, $this->nearFull()->count());

        $this->travel(56)->minutes();
        $this->scan();
        $this->assertSame(1, $this->nearFull()->count());
    }

    public function test_no_warning_without_a_server_of_ours(): void
    {
        $this->running(null, 500);
        $this->scan();
        $this->assertSame(0, LiveAlert::count());
        $this->assertSame(500, MediaServerDailyStat::where('scope', 'all')->sole()->peak_seats);
    }

    public function test_each_day_keeps_its_highest_numbers(): void
    {
        $one = $this->server(1);
        $this->online = 65;
        $class = $this->running($one, 70, 65);
        $this->scan();
        $class->end();
        $this->online = 0;
        $this->running($one, 10);
        $this->scan();

        $row = MediaServerDailyStat::where('media_server_id', $one->id)->sole();
        $this->assertSame([70, 65, 2, 0], [$row->peak_seats, $row->peak_participants, $row->classes_count, $row->down_minutes]);

        $this->stopped = true;
        $this->scan();
        $this->scan();
        $this->assertSame(2, $row->fresh()->down_minutes);

        $this->stopped = false;
        $this->travel(1)->days(); // yesterday's class, never ended, gives its places back
        $this->running($one, 10);
        $this->scan();
        $this->assertSame(2, MediaServerDailyStat::where('media_server_id', $one->id)->count());

        $history = app(MediaServerStats::class)->history(30);
        $this->assertCount(30, $history);
        $this->assertSame([0, 70, 10], array_slice(array_column($history, 'peak_seats'), -3));
        $this->assertSame(['classes' => 3, 'peak_seats' => 70, 'down_minutes' => 2], app(MediaServerStats::class)->perServer()[$one->id]);
    }

    public function test_the_page_shows_the_balance_of_each_server_and_where_the_classes_are(): void
    {
        $this->actingAs($this->superAdmin());
        Filament::setCurrentPanel(Filament::getPanel('control'));
        $one = $this->server(1);
        $here = $this->running($one, 85, 60);
        $there = $this->running(null, 5);
        $this->scan();

        Livewire::test(ListMediaServers::class)->assertCanSeeTableRecords([$one])
            ->assertSeeHtml('<b>85</b> من 100')->assertSee('باقي 15')->assertSee('1 حصة، الذروة 85');
        Livewire::test(MediaServerBalance::class)->assertSee('85%')->assertSee('أكبر فوج يتسع له خادم الآن: 15')->assertSee('منها 1 على الخادم الحالي');
        Livewire::test(RunningClasses::class)->assertCanSeeTableRecords([$here, $there])->assertSee('الخادم الحالي');
        Livewire::test(MediaServerHistoryChart::class)->assertOk();
    }

    public function test_staff_without_the_settings_permission_see_none_of_it(): void
    {
        $this->actingAs($this->staff(['operations_manager']));
        Filament::setCurrentPanel(Filament::getPanel('control'));

        $this->assertFalse(MediaServerBalance::canView());
        $this->assertFalse(RunningClasses::canView());
        $this->get('/control/media-servers')->assertForbidden();
    }
}
