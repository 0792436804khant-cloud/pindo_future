<?php

namespace App\Http\Controllers\Api\Institution;

use App\Http\Controllers\Controller;
use App\Http\Requests\Institution\StoreInstitutionCohortRequest;
use App\Http\Requests\Institution\UpdateInstitutionCohortRequest;
use App\Models\StudyCohort;
use App\Services\Institutions\InstitutionCohortService;
use App\Services\Streaming\SpeakingReportService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Gate;

/** The institution's cohorts, their teachers, and how much their students speak. */
class InstitutionCohortsController extends Controller
{
    public function __construct(private readonly InstitutionCohortService $cohorts) {}

    public function index(Request $request): JsonResponse
    {
        $institution = $request->user()->ownedInstitution;
        Gate::authorize('view', $institution);

        return response()->json(['status' => 'success', 'data' => $this->cohorts->list($institution)]);
    }

    /** One cohort with its students, the teacher's sessions (attendance, recordings) and its money. */
    public function show(Request $request, int $cohortId): JsonResponse
    {
        $institution = $request->user()->ownedInstitution;
        Gate::authorize('manageCohorts', $institution);

        return response()->json([
            'status' => 'success',
            'data' => $this->cohorts->detail($institution, StudyCohort::findOrFail($cohortId)),
        ]);
    }

    public function store(StoreInstitutionCohortRequest $request): JsonResponse
    {
        $cohort = $this->cohorts->create($request->user()->ownedInstitution, $request->validated());

        return response()->json([
            'status' => 'success',
            'message' => $cohort->isFree() ? 'أُنشئ الفوج المجاني، وأرسلناه إلى الإدارة. يُفتح للتلاميذ بعد موافقتها.' : 'تم إنشاء الفوج وإسناده للأستاذ.',
            'data' => $this->cohorts->forOwner($cohort->load('teacher:id,name,teacher_id')),
        ], 201);
    }

    public function update(UpdateInstitutionCohortRequest $request, int $cohortId): JsonResponse
    {
        $institution = $request->user()->ownedInstitution;
        $cohort = $this->cohorts->update($institution, StudyCohort::findOrFail($cohortId), $request->validated());

        return response()->json([
            'status' => 'success',
            'message' => 'تم حفظ الفوج.',
            'data' => $this->cohorts->forOwner($cohort->load('teacher:id,name,teacher_id')),
        ]);
    }

    /** Speaking mode report for one of the institution's cohorts. */
    public function speakingReport(Request $request, int $cohortId, SpeakingReportService $reports): JsonResponse
    {
        $cohort = StudyCohort::findOrFail($cohortId);
        $this->cohorts->assertOwns($request->user()->ownedInstitution, $cohort);
        Gate::authorize('viewSpeakingReport', $cohort);

        return response()->json(['status' => 'success', 'report' => $reports->cohortReport($cohort)]);
    }
}
