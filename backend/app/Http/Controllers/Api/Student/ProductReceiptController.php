<?php

namespace App\Http\Controllers\Api\Student;

use App\Http\Controllers\Controller;
use App\Http\Requests\Payment\SubmitReceiptRequest;
use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\Course;
use App\Services\Admin\AdminActionException;
use App\Services\Cohorts\ExtraSessionService;
use App\Services\Payments\PaidProduct;
use App\Services\Payments\ReceiptSubmissionService;
use App\Support\ReceiptResponse;
use Illuminate\Http\JsonResponse;

/** Receipts for what is sold apart from the cohort offers: one extra session, or a course. */
class ProductReceiptController extends Controller
{
    public function __construct(private readonly ReceiptSubmissionService $receipts) {}

    public function extraSession(string $sessionId, SubmitReceiptRequest $request, ExtraSessionService $extraSessions): JsonResponse
    {
        $student = $request->user();
        $session = ClassroomSession::with('cohort.institution')->bySessionId($sessionId)->firstOrFail();

        if (! $session->cohort || ! $extraSessions->isPaidExtra($session)) {
            throw new AdminActionException('هذه الحصة لا تُدفع وحدها.');
        }
        if ($session->isEnded() || $session->status === ClassroomSession::STATUS_CANCELLED || $session->isExpired()) {
            throw new AdminActionException('هذه الحصة انتهت أو أُلغيت. لا ترسل وصلاً لها.');
        }
        $isMember = CohortMember::where('cohort_id', $session->cohort_id)->where('student_id', $student->id)->active()->exists();
        if (! $isMember) {
            throw new AdminActionException('الحصص الإضافية للمشتركين في الفوج. اشترك أو جدد اشتراكك أولاً.');
        }
        if ($extraSessions->hasPaid($session, $student->id)) {
            throw new AdminActionException('دفعت هذه الحصة من قبل، ويمكنك دخولها في موعدها.');
        }

        return ReceiptResponse::sent($this->receipts->submit($student, PaidProduct::extraSession($session), $request->file('receipt'), $request->validated()));
    }

    public function course(int $courseId, SubmitReceiptRequest $request): JsonResponse
    {
        $course = Course::published()->with('institution')->findOrFail($courseId);
        if ($course->institution_id !== null && ! $course->institution?->isApproved()) {
            throw new AdminActionException('المؤسسة صاحبة هذه الدورة غير متاحة حالياً.');
        }
        if ((float) $course->price <= 0) {
            throw new AdminActionException('هذه الدورة مجانية. سجّل فيها مباشرة دون وصل.');
        }

        return ReceiptResponse::sent($this->receipts->submit($request->user(), PaidProduct::course($course), $request->file('receipt'), $request->validated()));
    }
}
