<?php

namespace App\Http\Controllers\Api\Admin;

use App\Http\Controllers\Controller;
use App\Http\Requests\Institution\InstitutionDecisionRequest;
use App\Models\Institution;
use App\Services\Admin\InstitutionReviewService;
use App\Services\Institutions\InstitutionService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/** Review queue of language schools and academies (permissions checked by the routes). */
class InstitutionAdminController extends Controller
{
    public function __construct(
        private readonly InstitutionReviewService $review,
        private readonly InstitutionService $institutions,
    ) {}

    public function index(Request $request): JsonResponse
    {
        $status = $request->query('status');
        $items = Institution::query()
            ->with('owner:id,name,email,phone')
            ->when(in_array($status, [Institution::STATUS_PENDING, Institution::STATUS_APPROVED, Institution::STATUS_REJECTED, Institution::STATUS_SUSPENDED], true),
                fn ($q) => $q->where('status', $status))
            ->latest()
            ->limit(200)
            ->get()
            ->map(fn (Institution $i) => $this->present($i));

        return response()->json(['status' => 'success', 'data' => $items]);
    }

    public function approve(Request $request, int $id): JsonResponse
    {
        $institution = $this->review->approve(Institution::findOrFail($id), $request->user());

        return response()->json(['status' => 'success', 'message' => 'تم قبول المؤسسة.', 'data' => $this->present($institution)]);
    }

    public function reject(InstitutionDecisionRequest $request, int $id): JsonResponse
    {
        $institution = $this->review->reject(Institution::findOrFail($id), $request->validated('reason'), $request->user());

        return response()->json(['status' => 'success', 'message' => 'تم رفض الملف وإشعار المؤسسة.', 'data' => $this->present($institution)]);
    }

    public function suspend(InstitutionDecisionRequest $request, int $id): JsonResponse
    {
        $institution = $this->review->suspend(Institution::findOrFail($id), $request->validated('reason'), $request->user());

        return response()->json(['status' => 'success', 'message' => 'تم تعليق المؤسسة.', 'data' => $this->present($institution)]);
    }

    public function reinstate(Request $request, int $id): JsonResponse
    {
        $institution = $this->review->reinstate(Institution::findOrFail($id), $request->user());

        return response()->json(['status' => 'success', 'message' => 'رُفع التعليق.', 'data' => $this->present($institution)]);
    }

    private function present(Institution $institution): array
    {
        return $this->institutions->ownerSummary($institution) + [
            'owner' => $institution->owner?->only(['id', 'name', 'email', 'phone']),
            'created_at' => $institution->created_at?->toIso8601String(),
        ];
    }
}
