<?php

namespace App\Http\Controllers\Api\Institution;

use App\Http\Controllers\Controller;
use App\Http\Requests\Institution\InviteMemberRequest;
use App\Http\Requests\Institution\UpdateMemberRequest;
use App\Models\InstitutionMember;
use App\Services\Institutions\InstitutionMembershipService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Gate;

/** The institution's teachers: list, invite, change role, remove. */
class InstitutionMembersController extends Controller
{
    public function __construct(private readonly InstitutionMembershipService $members) {}

    public function index(Request $request): JsonResponse
    {
        $institution = $request->user()->ownedInstitution;
        Gate::authorize('view', $institution);

        return response()->json(['status' => 'success', 'data' => $this->members->list($institution)]);
    }

    public function store(InviteMemberRequest $request): JsonResponse
    {
        $member = $this->members->invite(
            $request->user()->ownedInstitution,
            $request->user(),
            $request->validated('identifier'),
            $request->validated('role', InstitutionMember::ROLE_TEACHER),
        );

        return response()->json([
            'status' => 'success',
            'message' => "أرسلنا الدعوة إلى {$member->user->name}.",
            'data' => $this->members->presentForInstitution($member),
        ], 201);
    }

    public function update(UpdateMemberRequest $request, int $memberId): JsonResponse
    {
        $member = $this->find($request, $memberId);
        $member = $this->members->changeRole($member, $request->validated('role'));

        return response()->json([
            'status' => 'success',
            'message' => 'تم تغيير الدور.',
            'data' => $this->members->presentForInstitution($member),
        ]);
    }

    public function destroy(Request $request, int $memberId): JsonResponse
    {
        Gate::authorize('manageMembers', $request->user()->ownedInstitution);
        $member = $this->members->remove($this->find($request, $memberId), $request->user());

        return response()->json([
            'status' => 'success',
            'message' => 'تمت إزالة الأستاذ من المؤسسة.',
            'data' => $this->members->presentForInstitution($member),
        ]);
    }

    private function find(Request $request, int $memberId): InstitutionMember
    {
        return InstitutionMember::where('institution_id', $request->user()->ownedInstitution->id)->findOrFail($memberId);
    }
}
