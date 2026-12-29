<?php

namespace App\Support;

use App\Models\CaseMessage;
use App\Models\ContentReport;
use App\Models\SupportCase;
use Illuminate\Support\Str;

/** One shape for the app, whether the conversation is a case or a report. */
class SupportCasePresenter
{
    public static function summary(SupportCase|ContentReport $case): array
    {
        $isReport = $case instanceof ContentReport;
        $waitingForUser = $case->isOpen() && ($isReport
            ? $case->messages->last()?->from_staff === true
            : $case->waiting_on === SupportCase::WAITING_USER);

        return [
            'type' => $isReport ? 'reports' : 'cases',
            'id' => $case->id,
            'title' => $isReport ? "بلاغ: {$case->reasonLabel()}" : $case->reasonLabel(),
            'order_id' => $isReport ? null : $case->order_id,
            'is_open' => $case->isOpen(),
            'waiting_for_you' => $waitingForUser,
            'status_label' => self::status($case, $waitingForUser),
            'created_at' => $case->created_at?->toIso8601String(),
            'updated_at' => $case->updated_at?->toIso8601String(),
        ];
    }

    public static function preview(SupportCase|ContentReport $case): array
    {
        $last = $case->messages->last();

        return self::summary($case) + [
            'order_number' => $case instanceof SupportCase ? $case->order?->order_number : null,
            'last_message' => $last ? Str::limit($last->body ?? 'صورة', 90) : null,
        ];
    }

    public static function full(SupportCase|ContentReport $case): array
    {
        $case->loadMissing('messages');
        $isReport = $case instanceof ContentReport;
        $order = $isReport ? null : $case->order;

        return self::preview($case) + [
            'details' => $isReport ? $case->details : null,
            'reported_text' => $isReport ? $case->reported_text : null,
            // The note of a report is for the staff; its reporter gets a message instead.
            'decision_note' => $isReport ? null : $case->decision_note,
            'refund_amount' => $isReport || $case->refund_amount === null ? null : (float) $case->refund_amount,
            'refund_reference' => $isReport ? null : $case->refund_reference,
            'added_days' => $isReport ? 0 : $case->added_days,
            'added_sessions' => $isReport ? 0 : $case->added_sessions,
            'order' => $order ? [
                'id' => $order->id,
                'order_number' => $order->order_number,
                'product_name' => $order->productLabel(),
                'title' => $order->productTitle(),
                'amount' => (float) $order->amount,
                'status' => $order->status,
                'rejection_reason' => $order->rejection_reason,
            ] : null,
            'can_withdraw' => ! $isReport && $case->isOpen() && $case->category !== SupportCase::FROM_ADMIN,
            'messages' => $case->messages->map(fn (CaseMessage $m) => self::message($m))->values()->all(),
        ];
    }

    public static function message(CaseMessage $message): array
    {
        return [
            'id' => $message->id,
            // The user talks to the administration, not to one of its members.
            'from_staff' => $message->from_staff,
            'body' => $message->body,
            'image_url' => $message->imageUrl(),
            'created_at' => $message->created_at?->toIso8601String(),
        ];
    }

    /** @param array<string, string> $labels @return list<array{key: string, label: string}> */
    public static function options(array $labels): array
    {
        return array_map(fn (string $key, string $label) => compact('key', 'label'), array_keys($labels), $labels);
    }

    private static function status(SupportCase|ContentReport $case, bool $waitingForUser): string
    {
        return match (true) {
            // News from the administration does not always need an answer.
            $waitingForUser && $case instanceof SupportCase && $case->category === SupportCase::FROM_ADMIN => 'يمكنك الرد',
            $waitingForUser => 'الإدارة تنتظر ردك',
            $case->isOpen() => 'قيد المراجعة',
            $case instanceof ContentReport => 'انتهت المراجعة',
            default => SupportCase::DECISIONS[$case->decision] ?? 'مغلق',
        };
    }
}
