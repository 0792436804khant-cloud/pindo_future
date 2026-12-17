<?php

namespace App\Http\Controllers\Api\Institution;

use App\Http\Controllers\Controller;
use App\Http\Requests\Institution\UpdateInstitutionRequest;
use App\Http\Requests\Institution\UploadIdDocumentRequest;
use App\Models\Institution;
use App\Services\Institutions\InstitutionService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/** The institution owner's own institution: profile, status and the owner's ID card. */
class InstitutionController extends Controller
{
    public function __construct(private readonly InstitutionService $institutions) {}

    public function show(Request $request): JsonResponse
    {
        $institution = $this->institution($request);

        return response()->json(['status' => 'success', 'data' => $this->institutions->ownerSummary($institution)]);
    }

    public function update(UpdateInstitutionRequest $request): JsonResponse
    {
        $institution = $this->institutions->updateProfile($this->institution($request), $request->validated());

        return response()->json([
            'status' => 'success',
            'message' => 'تم حفظ ملف المؤسسة.',
            'data' => $this->institutions->ownerSummary($institution),
        ]);
    }

    public function uploadIdDocument(UploadIdDocumentRequest $request): JsonResponse
    {
        $institution = $this->institutions->storeIdDocument($this->institution($request), $request->file('document'));
        $this->institutions->notifyReviewers($institution);

        return response()->json([
            'status' => 'success',
            'message' => 'استلمنا بطاقة الهوية. ستراجعها الإدارة ونعلمك بالنتيجة.',
            'data' => $this->institutions->ownerSummary($institution),
        ]);
    }

    private function institution(Request $request): Institution
    {
        return $request->user()->ownedInstitution;
    }
}
