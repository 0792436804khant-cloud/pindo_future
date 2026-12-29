<?php

namespace App\Http\Controllers\Api\Teacher;

use App\Http\Controllers\Controller;
use App\Http\Requests\Teacher\VerificationDetailsRequest;
use App\Http\Requests\Teacher\VerificationDocumentRequest;
use App\Models\User;
use App\Services\Teachers\TeacherVerificationService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/** The verification tasks in the teacher's account. Every call answers with the new state. */
class VerificationTasksController extends Controller
{
    public function __construct(private readonly TeacherVerificationService $verification) {}

    public function show(Request $request): JsonResponse
    {
        return $this->answer($request->user());
    }

    public function update(VerificationDetailsRequest $request): JsonResponse
    {
        return $this->answer($this->verification->saveDetails($request->user(), $request->validated()));
    }

    public function storeDocument(string $slot, VerificationDocumentRequest $request): JsonResponse
    {
        return $this->answer($this->verification->storeDocument($request->user(), $slot, $request->validated('type'), $request->file('document')));
    }

    public function removeProof(Request $request): JsonResponse
    {
        return $this->answer($this->verification->removeProof($request->user()));
    }

    private function answer(User $teacher): JsonResponse
    {
        return response()->json(['status' => 'success', 'data' => $this->verification->state($teacher)]);
    }
}
