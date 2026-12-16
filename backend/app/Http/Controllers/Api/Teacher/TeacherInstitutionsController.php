<?php

namespace App\Http\Controllers\Api\Teacher;

use App\Http\Controllers\Controller;
use App\Models\InstitutionMember;
use App\Services\Institutions\InstitutionMembershipService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/** A teacher's side of institutions: invitations, and the institutions they work with. */
class TeacherInstitutionsController extends Controller
{
    public function __construct(private readonly InstitutionMembershipService $members) {}

    public function index(Request $request): JsonResponse
    {
        return response()->json(['status' => 'success', 'data' => $this->members->forTeacher($request->user())]);
    }

    public function accept(Request $request, int $membershipId): JsonResponse
    {
        $this->members->accept($this->find($request, $membershipId), $request->user());

        return response()->json([
            'status' => 'success',
            'message' => 'انضممت إلى المؤسسة. ستظهر أفواجها التي تُسند إليك مع أفواجك.',
            'data' => $this->members->forTeacher($request->user()),
        ]);
    }

    public function decline(Request $request, int $membershipId): JsonResponse
    {
        $this->members->decline($this->find($request, $membershipId), $request->user());

        return response()->json([
            'status' => 'success',
            'message' => 'تم رفض الدعوة.',
            'data' => $this->members->forTeacher($request->user()),
        ]);
    }

    public function leave(Request $request, int $membershipId): JsonResponse
    {
        $this->members->leave($this->find($request, $membershipId), $request->user());

        return response()->json([
            'status' => 'success',
            'message' => 'غادرت المؤسسة. أفواجك الخاصة لم تتأثر.',
            'data' => $this->members->forTeacher($request->user()),
        ]);
    }

    /** Only the teacher's own memberships: another teacher's id is a 404. */
    private function find(Request $request, int $membershipId): InstitutionMember
    {
        return InstitutionMember::where('user_id', $request->user()->id)->with('institution')->findOrFail($membershipId);
    }
}
