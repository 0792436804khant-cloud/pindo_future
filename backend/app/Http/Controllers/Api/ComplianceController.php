<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Http\Requests\Support\ContentReportRequest;
use App\Services\Support\ContentReportService;
use Illuminate\Http\JsonResponse;

class ComplianceController extends Controller
{
    /** Report a person, a message or a session (App Store guideline 1.2). */
    public function report(ContentReportRequest $request, ContentReportService $reports): JsonResponse
    {
        $report = $reports->submit($request->user(), $request->validated());

        return response()->json([
            'message' => 'وصلنا بلاغك. نراجعه خلال 24 ساعة ونخبرك بالنتيجة، ولا نخبر أحداً باسمك.',
            'report_id' => $report->id,
            'status' => $report->status,
        ], 201);
    }
}
