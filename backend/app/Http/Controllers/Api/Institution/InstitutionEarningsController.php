<?php

namespace App\Http\Controllers\Api\Institution;

use App\Http\Controllers\Api\Teacher\TeacherEarningsController;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Gate;

/**
 * The institution's money. Its cohorts' earnings are recorded on the owner's account, so the
 * owner uses the same balance, payout accounts and withdrawal flow as a teacher, once approved.
 */
class InstitutionEarningsController extends Controller
{
    public function __construct(private readonly TeacherEarningsController $earnings) {}

    public function index(Request $request): JsonResponse
    {
        Gate::authorize('manageMoney', $request->user()->ownedInstitution);

        return $this->earnings->index($request);
    }

    public function savePayoutAccounts(Request $request): JsonResponse
    {
        Gate::authorize('manageMoney', $request->user()->ownedInstitution);

        return $this->earnings->savePayoutAccounts($request);
    }

    public function requestPayout(Request $request): JsonResponse
    {
        Gate::authorize('manageMoney', $request->user()->ownedInstitution);

        return $this->earnings->requestPayout($request);
    }
}
