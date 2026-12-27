<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Http\Requests\Cohort\RejectJoinRequest;
use App\Models\CohortJoinRequest;
use App\Services\Cohorts\CohortJoinRequestService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Gate;

/** Students waiting to enter free cohorts, for the teacher and for the institution. */
class CohortJoinRequestController extends Controller
{
    public function __construct(private readonly CohortJoinRequestService $requests) {}

    /** Only the cohorts this person teaches or manages: anyone else gets an empty list. */
    public function index(Request $request): JsonResponse
    {
        $validated = $request->validate(['cohort_id' => ['nullable', 'integer', 'min:1']]);

        return response()->json([
            'status' => 'success',
            'data' => $this->requests->waitingFor($request->user(), isset($validated['cohort_id']) ? (int) $validated['cohort_id'] : null),
        ]);
    }

    public function accept(Request $request, CohortJoinRequest $joinRequest): JsonResponse
    {
        Gate::authorize('answerJoinRequests', $joinRequest->cohort);
        $this->requests->accept($joinRequest, $request->user());

        return response()->json(['status' => 'success', 'message' => 'دخل التلميذ إلى الفوج، ووصلته رسالة.']);
    }

    public function reject(RejectJoinRequest $request, CohortJoinRequest $joinRequest): JsonResponse
    {
        $this->requests->reject($joinRequest, $request->user(), $request->validated('reason'));

        return response()->json(['status' => 'success', 'message' => 'رفضت الطلب، ووصلت رسالة إلى التلميذ.']);
    }
}
