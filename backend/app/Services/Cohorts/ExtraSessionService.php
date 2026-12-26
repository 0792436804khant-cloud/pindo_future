<?php

namespace App\Services\Cohorts;

use App\Models\ClassroomSession;
use App\Models\Order;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Support\Collection;

/** Extra sessions sold one by one: each is its own product, paid with its own receipt. */
class ExtraSessionService
{
    public function isPaidExtra(ClassroomSession $session): bool
    {
        return $session->session_category === ClassroomSession::CATEGORY_EXTRA_PAID && (float) $session->extra_price_dzd > 0;
    }

    public function hasPaid(ClassroomSession $session, int $studentId): bool
    {
        return $this->orders()->where('classroom_session_id', $session->id)
            ->where('user_id', $studentId)
            ->where('status', Order::STATUS_COMPLETED)
            ->exists();
    }

    /** @return Collection<int, string> session id => 'pending' or 'completed', for the student's screens */
    public function paymentsOf(int $studentId, iterable $sessionIds): Collection
    {
        return $this->orders()->where('user_id', $studentId)
            ->whereIn('classroom_session_id', collect($sessionIds))
            ->whereIn('status', [Order::STATUS_PENDING, Order::STATUS_COMPLETED])
            ->orderByRaw('case when status = ? then 1 else 0 end', [Order::STATUS_COMPLETED])
            ->pluck('status', 'classroom_session_id');
    }

    /** Students paid for this session (or sent a receipt): it cannot simply be deleted. */
    public function hasPayments(ClassroomSession $session): bool
    {
        return $this->orders()->where('classroom_session_id', $session->id)
            ->whereIn('status', [Order::STATUS_PENDING, Order::STATUS_COMPLETED])
            ->exists();
    }

    private function orders(): Builder
    {
        return Order::query()->where('package_type', Order::PRODUCT_EXTRA_SESSION);
    }
}
