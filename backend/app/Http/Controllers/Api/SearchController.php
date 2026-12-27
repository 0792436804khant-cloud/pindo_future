<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Http\Requests\SearchRequest;
use App\Services\Search\SearchService;
use Illuminate\Http\JsonResponse;

class SearchController extends Controller
{
    /** One search box for teachers, live classes, schools, academies and cohorts. */
    public function __invoke(SearchRequest $request, SearchService $search): JsonResponse
    {
        $offset = $request->integer('offset');
        $found = $search->find((string) $request->validated('q'), $request->validated('type'), $request->integer('limit', 20), $offset, $request->user('sanctum'));

        return response()->json([
            'status' => 'success',
            'query' => (string) $request->validated('q'),
            'total' => $found['total'],
            'has_more' => $offset + count($found['items']) < $found['total'],
            'data' => $found['items'],
        ]);
    }
}
