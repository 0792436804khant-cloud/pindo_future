<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Http\Requests\Support\CaseMessageRequest;
use App\Http\Requests\Support\OpenComplaintRequest;
use App\Http\Requests\Support\OpenSupportCaseRequest;
use App\Models\ContentReport;
use App\Models\Order;
use App\Models\SupportCase;
use App\Services\Support\ContentReportService;
use App\Services\Support\SupportCaseService;
use App\Support\SupportCasePresenter;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Gate;

/** The user's conversations with the administration. */
class SupportCaseController extends Controller
{
    public function __construct(private readonly SupportCaseService $cases) {}

    public function index(Request $request): JsonResponse
    {
        $user = $request->user();
        $cases = SupportCase::with(['messages', 'order'])->where('user_id', $user->id)->latest('updated_at')->limit(50)->get();
        $reports = ContentReport::with('messages')->where('reporter_id', $user->id)->latest('updated_at')->limit(50)->get();

        return response()->json([
            'status' => 'success',
            'data' => $cases->toBase()->merge($reports)
                ->sortByDesc('updated_at')->sortByDesc(fn ($case) => $case->isOpen())->values()
                ->map(fn ($case) => SupportCasePresenter::preview($case)),
        ]);
    }

    public function store(OpenSupportCaseRequest $request): JsonResponse
    {
        $case = $this->cases->ask($request->user(), $request->validated('category'), $request->validated('message'), $request->file('image'));

        return $this->conversation($case, 201);
    }

    public function complain(int $orderId, OpenComplaintRequest $request): JsonResponse
    {
        $order = Order::where('user_id', $request->user()->id)->findOrFail($orderId);
        $case = $this->cases->complain($order, $request->user(), $request->validated('reason'), $request->validated('message'), $request->file('image'));

        return $this->conversation($case, 201);
    }

    public function show(string $type, int $id): JsonResponse
    {
        return $this->conversation($this->find($type, $id));
    }

    public function reply(string $type, int $id, CaseMessageRequest $request, ContentReportService $reports): JsonResponse
    {
        $case = $this->find($type, $id);
        $case instanceof ContentReport
            ? $reports->reply($case, $request->user(), $request->validated('message'), $request->file('image'))
            : $this->cases->reply($case, $request->user(), $request->validated('message'), $request->file('image'));

        return $this->conversation($case, 201);
    }

    public function withdraw(int $id): JsonResponse
    {
        return $this->conversation($this->cases->withdraw($this->find('cases', $id)));
    }

    private function find(string $type, int $id): SupportCase|ContentReport
    {
        $case = $type === 'reports' ? ContentReport::findOrFail($id) : SupportCase::findOrFail($id);
        Gate::authorize('participate', $case);

        return $case;
    }

    private function conversation(SupportCase|ContentReport $case, int $status = 200): JsonResponse
    {
        return response()->json(['status' => 'success', 'data' => SupportCasePresenter::full($case->fresh())], $status);
    }
}
