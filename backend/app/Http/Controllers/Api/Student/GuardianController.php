<?php

namespace App\Http\Controllers\Api\Student;

use App\Http\Controllers\Controller;
use App\Models\ParentStudent;
use App\Models\Role;
use App\Services\CacheManagerService;
use App\Services\GuardianLinkService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/** The student's own guardians: who follows them, the code to link one, and removing one. */
class GuardianController extends Controller
{
    public function index(Request $request): JsonResponse
    {
        abort_unless($request->user()->role === Role::STUDENT, 403);

        return $this->guardians($request);
    }

    public function destroy(Request $request, int $guardianId, GuardianLinkService $links, CacheManagerService $cache): JsonResponse
    {
        abort_unless($request->user()->role === Role::STUDENT, 403);
        if (! $links->removeByStudent($request->user(), $guardianId)) {
            return response()->json(['status' => 'error', 'message' => 'هذا الولي غير مرتبط بحسابك.'], 404);
        }
        $cache->invalidateStudent($request->user()->id);

        return $this->guardians($request, 'تم حذف الولي وتغيير رمز الربط.');
    }

    private function guardians(Request $request, ?string $message = null): JsonResponse
    {
        $student = $request->user()->refresh();

        return response()->json(array_filter(['status' => 'success', 'message' => $message]) + [
            'data' => [
                'guardian_link_code' => $student->guardian_link_code,
                'guardians' => ParentStudent::where('student_id', $student->id)
                    ->where('status', 'active')
                    ->with('parent:id,name')
                    ->latest('linked_at')
                    ->get()
                    ->map(fn (ParentStudent $link) => [
                        'id' => $link->parent_id,
                        'name' => $link->parent?->name ?? 'ولي',
                        'relationship' => $link->relationship,
                        'linked_at' => $link->linked_at?->toIso8601String(),
                    ])->all(),
            ],
        ]);
    }
}
