<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\Institution;
use App\Services\Institutions\InstitutionService;
use App\Support\PrivateDocument;
use Symfony\Component\HttpFoundation\Response;

/**
 * Serves an institution owner's ID card through a short-lived signed link
 * (InstitutionService::idDocumentUrl). The `signed` middleware rejects expired or altered links.
 */
class InstitutionDocumentController extends Controller
{
    public function show(int $institutionId): Response
    {
        $institution = Institution::findOrFail($institutionId);

        return PrivateDocument::show($institution->id_document_path, InstitutionService::ID_DOCUMENT_DIR);
    }
}
