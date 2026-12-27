<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\Institution;
use App\Models\StudyCohort;
use App\Services\Institutions\InstitutionCohortService;
use App\Services\Institutions\InstitutionService;
use App\Services\Search\SearchIndex;
use App\Services\Search\SearchService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/** What students see: approved language schools and academies, and the tracks catalog. */
class InstitutionPublicController extends Controller
{
    public function __construct(private readonly InstitutionService $institutions) {}

    public function catalog(): JsonResponse
    {
        return response()->json(['status' => 'success', 'data' => InstitutionService::catalog()]);
    }

    public function index(Request $request): JsonResponse
    {
        $request->validate([
            'type' => ['nullable', 'string', 'in:' . implode(',', Institution::TYPES)],
            'wilaya' => ['nullable', 'integer', 'min:1', 'max:69'],
            'search' => ['nullable', 'string', 'max:80'],
        ]);

        $items = Institution::approved()
            ->when($request->filled('type'), fn ($q) => $q->where('type', $request->query('type')))
            ->when($request->filled('wilaya'), fn ($q) => $q->where('wilaya', (int) $request->query('wilaya')))
            ->when($request->filled('search'), function ($q) use ($request) {
                $q->whereIn('id', app(SearchService::class)->ids(SearchIndex::INSTITUTION, (string) $request->query('search')));
            })
            ->withCount(['cohorts as active_cohorts_count' => fn ($q) => $q->openToStudents()])
            ->orderBy('name')
            ->limit(100)
            ->get()
            ->map(fn (Institution $i) => $this->institutions->publicSummary($i) + ['active_cohorts' => $i->active_cohorts_count]);

        return response()->json(['status' => 'success', 'data' => $items]);
    }

    public function show(string $slug, InstitutionCohortService $cohorts): JsonResponse
    {
        $institution = Institution::approved()->where('slug', $slug)->firstOrFail();

        $teachers = $institution->teachers()
            ->get(['users.id', 'users.name', 'users.teacher_id', 'users.is_verified'])
            ->map(fn ($t) => ['id' => $t->id, 'name' => $t->name, 'teacher_id' => $t->teacher_id, 'is_verified' => (bool) $t->is_verified]);

        $activeCohorts = StudyCohort::where('institution_id', $institution->id)
            ->openToStudents()
            ->with('teacher:id,name,teacher_id')
            ->orderByDesc('id')
            ->get()
            ->map(fn (StudyCohort $c) => $cohorts->present($c->asSeenByStudents()));

        return response()->json([
            'status' => 'success',
            'data' => $this->institutions->publicSummary($institution) + [
                'teachers' => $teachers,
                'cohorts' => $activeCohorts,
                'phone' => $institution->phone,
            ] + app(\App\Services\Profiles\ProfileShowcaseService::class)
                ->showcase(\App\Services\Profiles\ProfileOwner::institution($institution)),
        ]);
    }
}
