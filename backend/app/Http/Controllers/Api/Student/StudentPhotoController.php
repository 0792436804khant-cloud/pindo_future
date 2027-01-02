<?php

namespace App\Http\Controllers\Api\Student;

use App\Http\Controllers\Controller;
use App\Http\Requests\Student\UploadStudentPhotoRequest;
use App\Models\Role;
use App\Services\Profiles\StudentPhotoService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/** The signed-in student's own photo: nobody can change another student's. */
class StudentPhotoController extends Controller
{
    public function __construct(private readonly StudentPhotoService $photos) {}

    public function store(UploadStudentPhotoRequest $request): JsonResponse
    {
        $url = $this->photos->store($request->user(), $request->file('image'));

        return response()->json(['status' => 'success', 'message' => 'حُفظت صورتك.', 'data' => ['avatar_url' => $url]]);
    }

    public function destroy(Request $request): JsonResponse
    {
        abort_unless($request->user()->role === Role::STUDENT, 403);
        $this->photos->remove($request->user());

        return response()->json(['status' => 'success', 'message' => 'أُزيلت صورتك.', 'data' => ['avatar_url' => null]]);
    }
}
