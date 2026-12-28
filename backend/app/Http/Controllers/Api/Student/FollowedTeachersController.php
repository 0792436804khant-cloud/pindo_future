<?php

namespace App\Http\Controllers\Api\Student;

use App\Http\Controllers\Controller;
use App\Services\Teachers\TeacherFollowService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/** The teachers a student follows (routes are limited to student accounts). */
class FollowedTeachersController extends Controller
{
    public function __construct(private readonly TeacherFollowService $follows) {}

    public function index(Request $request): JsonResponse
    {
        return response()->json(['status' => 'success', 'data' => $this->follows->followedBy($request->user())]);
    }

    public function store(string $teacherId, Request $request): JsonResponse
    {
        $teacher = $this->follows->teacher($teacherId);
        $this->follows->follow($request->user(), $teacher);

        return response()->json(['status' => 'success', 'data' => $this->follows->state($teacher, $request->user())]);
    }

    public function destroy(string $teacherId, Request $request): JsonResponse
    {
        $teacher = $this->follows->teacher($teacherId);
        $this->follows->unfollow($request->user(), $teacher);

        return response()->json(['status' => 'success', 'data' => $this->follows->state($teacher, $request->user())]);
    }
}
