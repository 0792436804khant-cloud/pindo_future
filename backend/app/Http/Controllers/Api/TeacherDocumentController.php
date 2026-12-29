<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\User;
use App\Services\Teachers\TeacherVerificationService;
use App\Support\PrivateDocument;
use Symfony\Component\HttpFoundation\Response;

/** A teacher's identity document or certificate, through a short-lived signed link. */
class TeacherDocumentController extends Controller
{
    public function show(int $teacherId, string $slot, TeacherVerificationService $verification): Response
    {
        return PrivateDocument::show($verification->documentPath(User::findOrFail($teacherId), $slot), TeacherVerificationService::FOLDER);
    }
}
