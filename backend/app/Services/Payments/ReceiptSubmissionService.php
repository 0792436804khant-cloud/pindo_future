<?php

namespace App\Services\Payments;

use App\Models\AppNotification;
use App\Models\CohortMember;
use App\Models\Order;
use App\Models\User;
use App\Services\Admin\AdminActionException;
use App\Services\CacheManagerService;
use App\Support\PostalAccount;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;

/** A student sends a payment receipt. Nothing opens until the administration approves it. */
class ReceiptSubmissionService
{
    public function __construct(
        private readonly CacheManagerService $cache,
        private readonly ReceiptQueue $queue,
    ) {}

    /**
     * @param  array{payment_method: string, tx_reference?: ?string, notes?: ?string, shown_price?: ?float, sender_account?: ?string,
     *     sender_name?: ?string, paid_amount?: ?float, transfer_date?: ?string, destination_account?: ?string}  $input
     *
     * @throws ReceiptAlreadyPending
     */
    public function submit(User $student, PaidProduct $product, UploadedFile $file, array $input): Order
    {
        if (! $file->isValid() || $file->getSize() <= 0) {
            throw new AdminActionException('ملف الوصل المرفق فارغ أو غير صالح. يرجى إعادة اختيار صورة واضحة.');
        }
        if ($this->hasPending($student, $product)) {
            throw new ReceiptAlreadyPending;
        }

        $path = Storage::disk('public')->putFile('receipts', $file);
        if (! $path || ! Storage::disk('public')->exists($path)) {
            throw new AdminActionException('تعذر حفظ صورة الوصل على الخادم. يرجى المحاولة مجدداً.', 500);
        }

        try {
            $order = DB::transaction(fn () => $this->store($student, $product, $file, $path, $input));
        } catch (\Throwable $e) {
            Storage::disk('public')->delete($path);
            throw $e;
        }

        $this->cache->invalidateStudent($student->id);
        if ($product->teacherId) {
            $this->cache->invalidateTeacher($product->teacherId);
        }

        return $order;
    }

    private function store(User $student, PaidProduct $product, UploadedFile $file, string $path, array $input): Order
    {
        // One receipt at a time per product, even when the button is pressed twice.
        User::whereKey($student->id)->lockForUpdate()->first();
        if ($this->hasPending($student, $product)) {
            throw new ReceiptAlreadyPending;
        }

        $isOffer = $product->cohort !== null && $product->type !== Order::PRODUCT_EXTRA_SESSION;
        $member = $isOffer
            ? CohortMember::where('cohort_id', $product->cohort->id)->where('student_id', $student->id)->first()
            : null;
        $shownPrice = isset($input['shown_price']) ? (float) $input['shown_price'] : null;

        $sender = PostalAccount::parse($input['sender_account'] ?? null);

        $order = Order::create($product->target + [
            'user_id' => $student->id,
            'package_type' => $product->type,
            'amount' => $product->price(),
            'pricing_snapshot' => $product->pricing,
            'currency' => 'DZD',
            'status' => Order::STATUS_PENDING,
            'payment_method' => $input['payment_method'],
            'receipt_image_path' => $path,
            'receipt_hash' => hash_file('sha256', $file->getRealPath()),
            'tx_reference' => mb_strtoupper(preg_replace('/\s+/u', '', $input['tx_reference'] ?? '')) ?: null,
            'sender_account' => $sender?->number,
            'sender_ccp' => $sender?->ccp,
            'sender_name' => $input['sender_name'] ?? null,
            'paid_amount' => $input['paid_amount'] ?? null,
            'transfer_date' => $input['transfer_date'] ?? null,
            'destination_account' => $input['destination_account'] ?? null,
            'review_due_at' => $this->queue->dueAt($product),
            'payment_metadata' => [
                'original_filename' => $file->getClientOriginalName(),
                'mime_type' => $file->getClientMimeType(),
                'size_bytes' => $file->getSize(),
                'notes' => $input['notes'] ?? null,
                'is_renewal' => $member?->status === 'active',
                // Kept only when it differs: the student was shown another price than the one due.
                'shown_price' => $shownPrice !== null && abs($shownPrice - $product->price()) >= 1 ? $shownPrice : null,
            ],
        ]);

        if ($isOffer) {
            $this->reserveSeat($student, $product, $member);
        }
        $this->notify($order, $student, $product);

        return $order;
    }

    private function hasPending(User $student, PaidProduct $product): bool
    {
        return Order::where('user_id', $student->id)
            ->where($product->target)
            ->where('status', Order::STATUS_PENDING)
            ->exists();
    }

    private function reserveSeat(User $student, PaidProduct $product, ?CohortMember $member): void
    {
        if (! $member) {
            $sessions = $product->cohort->sessionsPerCycle();
            CohortMember::create([
                'cohort_id' => $product->cohort->id,
                'student_id' => $student->id,
                'status' => 'pending',
                'package_type' => $product->type,
                'price_paid_dzd' => $product->price(),
                'live_access' => false,
                'library_access' => false,
                'sessions_quota' => $sessions,
                'sessions_attended' => 0,
                'first_session_number' => 1,
                'last_session_number' => $sessions,
            ]);
        } elseif ($member->status === 'cancelled') {
            $member->update(['status' => 'pending', 'live_access' => false, 'library_access' => false]);
        }
    }

    private function notify(Order $order, User $student, PaidProduct $product): void
    {
        $label = $order->productLabel();
        $data = ['order_id' => $order->id, 'cohort_id' => $order->cohort_id, 'course_id' => $order->course_id];

        AppNotification::create([
            'user_id' => $student->id,
            'type' => 'subscription_pending',
            'title' => 'تم استلام وصل الدفع وهو قيد المراجعة',
            'body' => "وصلنا وصلك ({$order->order_number}): {$label}، «{$product->title}»، بمبلغ {$product->price()} دج. يصلك إشعار فور قبوله.",
            'data' => $data + ['order_number' => $order->order_number],
        ]);

        if ($product->teacherId) {
            AppNotification::create([
                'user_id' => $product->teacherId,
                'type' => 'cohort_receipt_submitted',
                'title' => 'وصل دفع جديد بانتظار المصادقة',
                'body' => "أرسل التلميذ {$student->name} وصل دفع ({$order->payment_method}): {$label}، «{$product->title}».",
                'data' => $data,
            ]);
        }
    }
}
