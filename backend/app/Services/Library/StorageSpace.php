<?php

namespace App\Services\Library;

use App\Models\LiveAlert;
use App\Services\Admin\AdminActionException;
use Illuminate\Support\Facades\Storage;

/**
 * The uploads volume is shared by videos, documents, receipts and the database backups. One long
 * recording must never leave the platform unable to accept a payment.
 */
class StorageSpace
{
    /** Refuses a big file that would eat into the reserved space of the disk it goes to. */
    public function assertRoomFor(int $bytes, string $disk = 'public'): void
    {
        if (config("filesystems.disks.{$disk}.driver") !== 'local') {
            return; // object storage grows by itself
        }
        $free = $this->freeBytes($disk);
        if ($free !== null && $free - $bytes < $this->reservedBytes()) {
            $this->warnAdministration();

            throw new AdminActionException('مساحة التخزين في المنصة لا تكفي لهذا الملف الآن. تم تنبيه الإدارة. احتفظ بالملف في جهازك وأعد الرفع لاحقاً.');
        }
    }

    public function freeBytes(string $disk = 'public'): ?int
    {
        $free = @disk_free_space($this->folder($disk));

        return $free === false ? null : (int) $free;
    }

    public function totalBytes(string $disk = 'public'): ?int
    {
        $total = @disk_total_space($this->folder($disk));

        return $total === false ? null : (int) $total;
    }

    public function usedPercent(): ?int
    {
        $total = $this->totalBytes();
        $free = $this->freeBytes();

        return $total && $free !== null ? (int) round(100 * ($total - $free) / $total) : null;
    }

    /** Opens or closes the alert of the control center. Run every minute with the other alerts. */
    public function check(): void
    {
        $percent = $this->usedPercent();
        if ($percent === null) {
            return;
        }
        if ($percent >= (int) config('uploads.warn_percent') || $this->freeBytes() < $this->reservedBytes()) {
            $this->warnAdministration();
        } else {
            LiveAlert::open()->where('type', LiveAlert::STORAGE_LOW)->update(['resolved_at' => now()]);
        }
    }

    private function warnAdministration(): void
    {
        $free = (int) $this->freeBytes();
        $full = $free < $this->reservedBytes();
        $message = sprintf(
            'مساحة التخزين مستعملة بنسبة %d%% والباقي %s غيغابايت. %s',
            (int) $this->usedPercent(),
            number_format($free / 1073741824, 1),
            $full ? 'رفع الفيديو متوقف حتى تُوسَّع المساحة أو تُحذف تسجيلات قديمة.' : 'وسّع المساحة أو احذف تسجيلات قديمة قبل أن يتوقف رفع الفيديو.',
        );
        $alert = LiveAlert::reopen(LiveAlert::STORAGE_LOW, $full ? 'critical' : 'warning', LiveAlert::STORAGE_LOW, $message);
        if ($alert->resolved_at === null && $alert->severity !== ($full ? 'critical' : 'warning')) {
            $alert->update(['severity' => $full ? 'critical' : 'warning', 'message' => $message]);
        }
    }

    private function reservedBytes(): int
    {
        return (int) config('uploads.reserved_mb') * 1048576;
    }

    private function folder(string $disk): string
    {
        $folder = Storage::disk($disk)->path('');

        return is_dir($folder) ? $folder : storage_path();
    }
}
