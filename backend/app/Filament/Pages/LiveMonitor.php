<?php

namespace App\Filament\Pages;

use App\Filament\Concerns\AdminGate;
use App\Models\ClassroomSession;
use App\Services\Admin\LiveOpsService;
use App\Services\Admin\StaffScopeService;
use Filament\Pages\Page;
use Filament\Support\Enums\Width;
use Livewire\Attributes\Url;
use Throwable;

/**
 * Hidden monitoring of a live class: the staff member watches and listens without publishing
 * anything and without appearing in the participant list (LiveKit "hidden" grant).
 */
class LiveMonitor extends Page
{
    protected string $view = 'filament.pages.live-monitor';

    protected static ?string $slug = 'live-ops/monitor';

    protected static ?string $title = 'مراقبة حصة';

    protected static bool $shouldRegisterNavigation = false;

    protected Width | string | null $maxContentWidth = Width::Full;

    #[Url]
    public ?int $session = null;

    public ?ClassroomSession $classroom = null;

    /** @var array{token: string, server_url: string, room: string}|null */
    public ?array $connection = null;

    public ?string $error = null;

    public static function canAccess(): bool
    {
        return AdminGate::allows('live.monitor');
    }

    public function mount(): void
    {
        $query = app(StaffScopeService::class)->sessions(ClassroomSession::query(), AdminGate::user());
        $this->classroom = $query->with(['teacher:id,name', 'cohort:id,name'])->find($this->session);
        abort_if($this->classroom === null, 404);

        if ($this->classroom->status !== ClassroomSession::STATUS_ACTIVE) {
            $this->error = 'هذه الحصة ليست مباشرة الآن.';

            return;
        }
        try {
            $this->connection = app(LiveOpsService::class)->monitorToken($this->classroom, AdminGate::user());
        } catch (Throwable $e) {
            report($e);
            $this->error = 'تعذر الاتصال بخادم البث: ' . $e->getMessage();
        }
    }

    public function getTitle(): string
    {
        return 'مراقبة: ' . ($this->classroom?->title ?? '');
    }
}
