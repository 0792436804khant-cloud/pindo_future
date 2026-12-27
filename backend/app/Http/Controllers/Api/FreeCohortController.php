<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Http\Requests\Cohort\FreeReviewRequest;
use App\Models\StudyCohort;
use App\Services\Cohorts\FreeCohortService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Gate;

/** The owner's side of the agreement with the administration about a free cohort. */
class FreeCohortController extends Controller
{
    public function __construct(private readonly FreeCohortService $free) {}

    public function request(FreeReviewRequest $request, StudyCohort $cohort): JsonResponse
    {
        $this->free->request($cohort, $request->user(), $request->validated('note'));

        return $this->answer('أرسلنا طلبك إلى الإدارة. تصلك رسالة عند الرد.', $cohort);
    }

    public function acceptTerms(Request $request, StudyCohort $cohort): JsonResponse
    {
        Gate::authorize('manageFree', $cohort);
        $this->free->acceptTerms($cohort, $request->user());

        return $this->answer('قبلت الشروط، والفوج مفتوح الآن للتلاميذ.', $cohort);
    }

    private function answer(string $message, StudyCohort $cohort): JsonResponse
    {
        return response()->json(['status' => 'success', 'message' => $message, 'data' => $this->free->state($cohort->fresh())]);
    }
}
