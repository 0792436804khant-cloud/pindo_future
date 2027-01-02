<?php

use App\Http\Controllers\Api\Admin\TeacherVerificationAdminController;
use App\Http\Controllers\Api\AppReleaseController;
use App\Http\Controllers\Api\AuthController;
use App\Http\Controllers\Api\CheckoutController;
use App\Http\Controllers\Api\ClassroomSessionController;
use App\Http\Controllers\Api\HealthController;
use App\Http\Controllers\Api\ParentOversightController;
use App\Http\Controllers\Api\PasswordResetController;
use App\Http\Controllers\Api\PublicCourseController;
use App\Http\Controllers\Api\Student\CohortEnrollmentController;
use App\Http\Controllers\Api\Teacher\CohortController;
use App\Http\Controllers\Api\Teacher\PlatformController;
use App\Http\Controllers\Api\Teacher\SessionController;
use App\Http\Controllers\Api\Teacher\TeacherCourseController;
use App\Http\Controllers\Api\Teacher\TeacherEarningsController;
use App\Http\Controllers\Api\Teacher\VerificationController;
use App\Http\Controllers\Api\ExamBankController;
use App\Http\Controllers\Api\TeacherPublicController;
use Illuminate\Support\Facades\Route;

/*
|--------------------------------------------------------------------------
| Pindo Future API Routes (v1)
|--------------------------------------------------------------------------
|
| All routes here are automatically prefixed with /api/v1 as defined
| in bootstrap/app.php.
|
*/

// Diagnostics & Liveness
Route::get('/health', [HealthController::class, 'check'])->name('api.v1.health');
// Published Android APK, checked by installed apps to offer updates.
Route::get('/app/android-release', [AppReleaseController::class, 'android'])
    ->middleware('throttle:60,1')
    ->name('api.v1.app.android-release');
Route::get('/ping', fn () => response()->json(['message' => 'pong', 'timestamp' => now()->toIso8601String()]));
Route::get('/taxonomy/university', fn () => response()->json([
    'status' => 'success',
    'data' => \App\Services\BilingualTaxonomyService::getUniversityCatalog(),
]))->name('api.v1.taxonomy.university');

// Authentication & Role-Based Access Control
Route::prefix('auth')->group(function () {
    // Throttled per IP; generous enough for a class registering together behind one CGNAT address.
    Route::post('/register', [AuthController::class, 'register'])
        ->middleware('throttle:30,1')
        ->name('api.v1.auth.register');
    Route::post('/login', [AuthController::class, 'login'])->name('api.v1.auth.login');

    // Forgotten password: a 6-digit code by email. Limits per account are in PasswordResetService.
    Route::post('/password/forgot', [PasswordResetController::class, 'send'])
        ->middleware('throttle:password-reset')
        ->name('api.v1.auth.password.forgot');
    Route::post('/password/reset', [PasswordResetController::class, 'reset'])
        ->middleware('throttle:password-reset')
        ->name('api.v1.auth.password.reset');

    Route::middleware('auth:sanctum')->group(function () {
        Route::get('/me', [AuthController::class, 'me'])->name('api.v1.auth.me');
        Route::post('/logout', [AuthController::class, 'logout'])->name('api.v1.auth.logout');
        Route::delete('/account', [AuthController::class, 'deleteAccount'])->name('api.v1.auth.account.delete');
        Route::post('/impersonation/end', [\App\Http\Controllers\Api\ImpersonationController::class, 'end'])->name('api.v1.auth.impersonation.end');
        Route::post('/web-handoff', [\App\Http\Controllers\Api\WebHandoffController::class, 'store'])
            ->middleware('throttle:20,1')
            ->name('api.v1.auth.web-handoff');
    });

    // Continue on the web app with a one-time code issued by the mobile app (5 minutes, single use).
    Route::post('/web-handoff/exchange', [\App\Http\Controllers\Api\WebHandoffController::class, 'exchange'])
        ->middleware('throttle:10,1')
        ->name('api.v1.auth.web-handoff.exchange');

    // Admin "view as user" (read-only, 15 minutes): one-time code from the control center.
    Route::post('/impersonation/exchange', [\App\Http\Controllers\Api\ImpersonationController::class, 'exchange'])
        ->middleware('throttle:10,1')
        ->name('api.v1.auth.impersonation.exchange');
});

// LiveKit server webhooks (signed with the LiveKit API secret) for the Live Ops center.
Route::post('/webhooks/livekit', \App\Http\Controllers\Api\Webhooks\LiveKitWebhookController::class)
    ->middleware('throttle:600,1')
    ->name('api.v1.webhooks.livekit');

// Apple App Store Guideline 1.2 UGC Safety & Moderation
Route::middleware('auth:sanctum')->prefix('compliance')->group(function () {
    Route::post('/report', [\App\Http\Controllers\Api\ComplianceController::class, 'report'])->middleware('throttle:20,1,report')->name('api.v1.compliance.report');
});

// Conversations with the administration: complaints about a receipt, questions, and reports.
Route::middleware('auth:sanctum')->prefix('support')->group(function () {
    Route::get('/cases', [\App\Http\Controllers\Api\SupportCaseController::class, 'index'])->name('api.v1.support.cases.index');
    Route::post('/cases', [\App\Http\Controllers\Api\SupportCaseController::class, 'store'])->middleware('throttle:10,1,support')->name('api.v1.support.cases.store');
    Route::post('/orders/{orderId}/complaint', [\App\Http\Controllers\Api\SupportCaseController::class, 'complain'])->whereNumber('orderId')->middleware('throttle:10,1,support')->name('api.v1.support.orders.complain');
    Route::post('/cases/{id}/withdraw', [\App\Http\Controllers\Api\SupportCaseController::class, 'withdraw'])->whereNumber('id')->name('api.v1.support.cases.withdraw');
    Route::get('/{type}/{id}', [\App\Http\Controllers\Api\SupportCaseController::class, 'show'])->whereIn('type', ['cases', 'reports'])->whereNumber('id')->name('api.v1.support.show');
    Route::post('/{type}/{id}/messages', [\App\Http\Controllers\Api\SupportCaseController::class, 'reply'])->whereIn('type', ['cases', 'reports'])->whereNumber('id')->middleware('throttle:20,1,support-reply')->name('api.v1.support.reply');
});

// Phase 2: Classroom Sessions & LiveKit WebRTC SFU Tokens
Route::post('/sessions/network-probe', [\App\Http\Controllers\Api\SessionTokenController::class, 'networkProbe'])
    ->middleware(['auth:sanctum', 'throttle:classroom-join'])
    ->name('api.v1.sessions.network_probe');
Route::get('/sessions/{sessionId}', [ClassroomSessionController::class, 'lookup'])->name('api.v1.sessions.lookup');
Route::post('/sessions/{sessionId}/token', [\App\Http\Controllers\Api\SessionTokenController::class, 'generate'])
    ->middleware('throttle:classroom-join')
    ->name('api.v1.sessions.token.generate');
Route::post('/sessions/{sessionId}/token/verify', [\App\Http\Controllers\Api\SessionTokenController::class, 'verify'])->name('api.v1.sessions.token.verify');

// Phase 2: Teacher Platform & Dynamic Session Management (Protected: auth + teacher)
Route::middleware(['auth:sanctum', 'teacher'])->prefix('teacher')->group(function () {
    // Teacher Unified Dashboard Payload
    Route::get('/dashboard', [\App\Http\Controllers\Api\Teacher\TeacherDashboardController::class, 'index'])->name('api.v1.teacher.dashboard');

    // Platform Profile & Deep Link Management
    Route::get('/platform', [PlatformController::class, 'show'])->name('api.v1.teacher.platform.show');
    Route::put('/platform', [PlatformController::class, 'update'])->name('api.v1.teacher.platform.update');

    // Dynamic Classroom Sessions Management
    Route::get('/sessions', [SessionController::class, 'index'])->name('api.v1.teacher.sessions.index');
    Route::post('/sessions', [SessionController::class, 'store'])->name('api.v1.teacher.sessions.store');
    Route::get('/sessions/{sessionId}', [SessionController::class, 'show'])->name('api.v1.teacher.sessions.show');
    Route::put('/sessions/{sessionId}', [SessionController::class, 'update'])->name('api.v1.teacher.sessions.update');
    Route::patch('/sessions/{sessionId}', [SessionController::class, 'update'])->name('api.v1.teacher.sessions.patch');
    Route::delete('/sessions/{sessionId}', [SessionController::class, 'destroy'])->name('api.v1.teacher.sessions.destroy');
    Route::post('/sessions/{sessionId}/start', [SessionController::class, 'start'])->name('api.v1.teacher.sessions.start');
    Route::post('/sessions/{sessionId}/end', [SessionController::class, 'end'])->name('api.v1.teacher.sessions.end');

    // Speaking mode: open and close students' microphones (ClassroomSessionPolicy::manageSpeaking)
    Route::prefix('/sessions/{sessionId}/speaking')->middleware('throttle:speaking-control')->group(function () {
        Route::get('/', [\App\Http\Controllers\Api\SpeakingModeController::class, 'show'])->name('api.v1.teacher.sessions.speaking.show');
        Route::patch('/', [\App\Http\Controllers\Api\SpeakingModeController::class, 'update'])->name('api.v1.teacher.sessions.speaking.update');
        Route::post('/grants', [\App\Http\Controllers\Api\SpeakingModeController::class, 'grant'])->name('api.v1.teacher.sessions.speaking.grant');
        Route::delete('/grants/{studentId}', [\App\Http\Controllers\Api\SpeakingModeController::class, 'revoke'])
            ->whereNumber('studentId')
            ->name('api.v1.teacher.sessions.speaking.revoke');
        Route::post('/open-all', [\App\Http\Controllers\Api\SpeakingModeController::class, 'openAll'])->name('api.v1.teacher.sessions.speaking.open_all');
        Route::post('/close-all', [\App\Http\Controllers\Api\SpeakingModeController::class, 'closeAll'])->name('api.v1.teacher.sessions.speaking.close_all');
        Route::post('/activity', [\App\Http\Controllers\Api\SpeakingReportController::class, 'activity'])->name('api.v1.teacher.sessions.speaking.activity');
        Route::get('/report', [\App\Http\Controllers\Api\SpeakingReportController::class, 'session'])->name('api.v1.teacher.sessions.speaking.report');
    });
    Route::get('/cohorts/{cohortId}/speaking-report', [\App\Http\Controllers\Api\SpeakingReportController::class, 'cohort'])
        ->whereNumber('cohortId')
        ->name('api.v1.teacher.cohorts.speaking_report');

    // Phase 1: Study Cohorts & Groups Engine (Independent Teacher Space)
    Route::get('/cohorts', [CohortController::class, 'index'])->name('api.v1.teacher.cohorts.index');
    Route::post('/cohorts', [CohortController::class, 'store'])->name('api.v1.teacher.cohorts.store');
    Route::get('/cohorts/{id}', [CohortController::class, 'show'])->name('api.v1.teacher.cohorts.show');
    Route::put('/cohorts/{id}', [CohortController::class, 'update'])->name('api.v1.teacher.cohorts.update');
    Route::delete('/cohorts/{id}', [CohortController::class, 'destroy'])->name('api.v1.teacher.cohorts.destroy');
    Route::get('/cohorts/{id}/members', [CohortController::class, 'members'])->name('api.v1.teacher.cohorts.members');
    Route::post('/cohorts/{id}/members', [CohortController::class, 'addMember'])->middleware('throttle:30,1,add-member')->name('api.v1.teacher.cohorts.members.add');
    Route::delete('/cohorts/{id}/members/{studentId}', [CohortController::class, 'removeMember'])->name('api.v1.teacher.cohorts.members.remove');
    Route::post('/cohorts/{id}/sessions', [CohortController::class, 'createSession'])->name('api.v1.teacher.cohorts.sessions.store');

    // Cohort Real Attendance Sheet & Sessions
    Route::get('/cohorts/{id}/attendance', [\App\Http\Controllers\Api\Teacher\CohortAttendanceController::class, 'index'])->name('api.v1.teacher.cohorts.attendance.index');
    Route::post('/cohorts/{id}/attendance/sessions', [\App\Http\Controllers\Api\Teacher\CohortAttendanceController::class, 'storeSession'])->name('api.v1.teacher.cohorts.attendance.sessions.store');
    Route::delete('/cohorts/{id}/attendance/sessions/{sessionId}', [\App\Http\Controllers\Api\Teacher\CohortAttendanceController::class, 'destroySession'])->name('api.v1.teacher.cohorts.attendance.sessions.destroy');
    Route::post('/cohorts/{id}/attendance/records', [\App\Http\Controllers\Api\Teacher\CohortAttendanceController::class, 'saveRecords'])->name('api.v1.teacher.cohorts.attendance.records.save');

    // Phase 3: Protected Educational Media & Recording Library
    Route::get('/recordings', [\App\Http\Controllers\Api\Teacher\LibraryController::class, 'allTeacherRecordings'])->name('api.v1.teacher.recordings.all');
    Route::post('/recordings/uploads/init', [\App\Http\Controllers\Api\Teacher\LibraryController::class, 'initChunkedUpload'])->name('api.v1.teacher.recordings.uploads.init');
    Route::post('/recordings/uploads/{uploadId}/chunk', [\App\Http\Controllers\Api\Teacher\LibraryController::class, 'uploadRecordingChunk'])->name('api.v1.teacher.recordings.uploads.chunk');
    Route::post('/recordings/uploads/{uploadId}/complete', [\App\Http\Controllers\Api\Teacher\LibraryController::class, 'completeChunkedUpload'])->name('api.v1.teacher.recordings.uploads.complete');
    Route::post('/sessions/{sessionId}/recordings/upload', [\App\Http\Controllers\Api\Teacher\LibraryController::class, 'uploadSessionRecording'])->name('api.v1.teacher.sessions.recordings.upload');
    Route::get('/recordings/{id}/stream', [\App\Http\Controllers\Api\Teacher\LibraryController::class, 'streamTeacherRecording'])->name('api.v1.teacher.recordings.stream');
    Route::get('/cohorts/{id}/recordings', [\App\Http\Controllers\Api\Teacher\LibraryController::class, 'getRecordings'])->name('api.v1.teacher.cohorts.recordings.index');
    Route::post('/cohorts/{id}/recordings', [\App\Http\Controllers\Api\Teacher\LibraryController::class, 'publishRecording'])->name('api.v1.teacher.cohorts.recordings.store');
    Route::put('/recordings/{id}', [\App\Http\Controllers\Api\Teacher\LibraryController::class, 'updateRecording'])->name('api.v1.teacher.recordings.update');
    Route::patch('/recordings/{id}', [\App\Http\Controllers\Api\Teacher\LibraryController::class, 'updateRecording'])->name('api.v1.teacher.recordings.patch');
    Route::delete('/recordings/{id}', [\App\Http\Controllers\Api\Teacher\LibraryController::class, 'deleteRecording'])->name('api.v1.teacher.recordings.destroy');
    Route::get('/cohorts/{id}/materials', [\App\Http\Controllers\Api\Teacher\LibraryController::class, 'getMaterials'])->name('api.v1.teacher.cohorts.materials.index');
    Route::post('/cohorts/{id}/materials', [\App\Http\Controllers\Api\Teacher\LibraryController::class, 'storeMaterial'])->name('api.v1.teacher.cohorts.materials.store');
    Route::post('/cohorts/{id}/materials/upload', [\App\Http\Controllers\Api\Teacher\LibraryController::class, 'uploadMaterial'])->name('api.v1.teacher.cohorts.materials.upload');
    Route::put('/materials/{id}', [\App\Http\Controllers\Api\Teacher\LibraryController::class, 'updateMaterial'])->name('api.v1.teacher.materials.update');
    Route::patch('/materials/{id}', [\App\Http\Controllers\Api\Teacher\LibraryController::class, 'updateMaterial'])->name('api.v1.teacher.materials.patch');
    Route::delete('/materials/{id}', [\App\Http\Controllers\Api\Teacher\LibraryController::class, 'deleteMaterial'])->name('api.v1.teacher.materials.destroy');

    // Teacher Accreditation & Verification Badge
    Route::get('/verification/status', [VerificationController::class, 'status'])->name('api.v1.teacher.verification.status');
    Route::post('/verification/request', [VerificationController::class, 'requestVerification'])->name('api.v1.teacher.verification.request');
    Route::get('/verification/tasks', [\App\Http\Controllers\Api\Teacher\VerificationTasksController::class, 'show'])->name('api.v1.teacher.verification.tasks');
    Route::patch('/verification/details', [\App\Http\Controllers\Api\Teacher\VerificationTasksController::class, 'update'])
        ->middleware('throttle:30,60,verification')->name('api.v1.teacher.verification.details');
    Route::post('/verification/documents/{slot}', [\App\Http\Controllers\Api\Teacher\VerificationTasksController::class, 'storeDocument'])
        ->whereIn('slot', ['id', 'proof'])->middleware('throttle:20,60,verification-files')->name('api.v1.teacher.verification.documents.store');
    Route::delete('/verification/documents/proof', [\App\Http\Controllers\Api\Teacher\VerificationTasksController::class, 'removeProof'])->name('api.v1.teacher.verification.documents.destroy');

    // Phase 5: Course & Curriculum Management
    Route::get('/courses', [TeacherCourseController::class, 'index'])->name('api.v1.teacher.courses.index');
    Route::post('/courses', [TeacherCourseController::class, 'store'])->name('api.v1.teacher.courses.store');
    Route::get('/courses/{id}', [TeacherCourseController::class, 'show'])->name('api.v1.teacher.courses.show');
    Route::put('/courses/{id}', [TeacherCourseController::class, 'update'])->name('api.v1.teacher.courses.update');
    Route::delete('/courses/{id}', [TeacherCourseController::class, 'destroy'])->name('api.v1.teacher.courses.destroy');
    Route::post('/courses/{id}/modules', [TeacherCourseController::class, 'storeModule'])->name('api.v1.teacher.courses.modules.store');
    Route::put('/modules/{moduleId}', [TeacherCourseController::class, 'updateModule'])->name('api.v1.teacher.modules.update');
    Route::delete('/modules/{moduleId}', [TeacherCourseController::class, 'destroyModule'])->name('api.v1.teacher.modules.destroy');
    Route::post('/modules/{moduleId}/lessons', [TeacherCourseController::class, 'storeLesson'])->name('api.v1.teacher.modules.lessons.store');
    Route::put('/lessons/{lessonId}', [TeacherCourseController::class, 'updateLesson'])->name('api.v1.teacher.lessons.update');
    Route::delete('/lessons/{lessonId}', [TeacherCourseController::class, 'destroyLesson'])->name('api.v1.teacher.lessons.destroy');
});

// Phase 4: Real-time In-Classroom Interactions (Chat & Attendance)
Route::middleware('auth:sanctum')->prefix('sessions/{sessionId}')->group(function () {
    Route::get('/messages', [\App\Http\Controllers\Api\ClassroomInteractionController::class, 'getMessages'])->name('api.v1.sessions.messages.index');
    Route::post('/messages', [\App\Http\Controllers\Api\ClassroomInteractionController::class, 'sendMessage'])
        ->middleware('throttle:chat-flood')
        ->name('api.v1.sessions.messages.store');
    Route::post('/attendance/join', [\App\Http\Controllers\Api\ClassroomInteractionController::class, 'recordJoin'])->name('api.v1.sessions.attendance.join');
    Route::post('/attendance/leave', [\App\Http\Controllers\Api\ClassroomInteractionController::class, 'recordLeave'])->name('api.v1.sessions.attendance.leave');
    // After (re)connecting, a student gets back the microphone the teacher already opened for them.
    Route::post('/speaking/sync', [\App\Http\Controllers\Api\SpeakingModeController::class, 'sync'])
        ->middleware('throttle:speaking-sync')
        ->name('api.v1.sessions.speaking.sync');
});

// Connection and encoder measurements sent by the app during a live class (see live:quality-report)
Route::post('/live/telemetry', [\App\Http\Controllers\Api\LiveTelemetryController::class, 'store'])
    ->middleware(['auth:sanctum', 'throttle:live-telemetry'])
    ->name('api.v1.live.telemetry.store');

// Signed Media Streaming Endpoint (Verified via HMAC signature + TTL)
Route::get('/media/recordings/{recordingCode}/stream', [\App\Http\Controllers\Api\Student\CohortLibraryController::class, 'serveSignedStream'])->name('api.v1.media.recordings.stream');
Route::get('/media/materials/{materialCode}/view', [\App\Http\Controllers\Api\Student\CohortLibraryController::class, 'serveSignedMaterial'])->name('api.v1.media.materials.view');
Route::get('/media/receipts/{orderId}', [\App\Http\Controllers\Api\ReceiptMediaController::class, 'show'])
    ->middleware('signed')
    ->whereNumber('orderId')
    ->name('api.v1.media.receipts.view');
Route::get('/media/case-images/{messageId}', [\App\Http\Controllers\Api\ReceiptMediaController::class, 'caseImage'])
    ->middleware('signed')
    ->whereNumber('messageId')
    ->name('api.v1.media.case_images.view');

// Phase 5: Public Teacher Showcase, Deep Links & Course Discovery
// Languages & Academies: tracks catalog and the approved language schools / academies.
Route::get('/tracks', [\App\Http\Controllers\Api\InstitutionPublicController::class, 'catalog'])->name('api.v1.tracks.catalog');
Route::get('/institutions', [\App\Http\Controllers\Api\InstitutionPublicController::class, 'index'])->name('api.v1.institutions.index');
Route::get('/institutions/{slug}', [\App\Http\Controllers\Api\InstitutionPublicController::class, 'show'])
    ->where('slug', '[a-z0-9-]+')
    ->name('api.v1.institutions.show');

// Public showcase of teachers and institutions: stories, photo, cover, results, gallery
Route::post('/stories/{storyId}/view', [\App\Http\Controllers\Api\ProfileShowcaseController::class, 'recordView'])
    ->whereNumber('storyId')->middleware('throttle:120,1')->name('api.v1.stories.view');

Route::get('/stories/feed', [\App\Http\Controllers\Api\ProfileShowcaseController::class, 'feed'])
    ->middleware(['auth:sanctum', 'throttle:60,1'])->name('api.v1.stories.feed');

Route::middleware(['auth:sanctum'])->prefix('profile')->group(function () {
    Route::get('/showcase', [\App\Http\Controllers\Api\ProfileShowcaseController::class, 'show'])->name('api.v1.profile.showcase');
    Route::post('/images', [\App\Http\Controllers\Api\ProfileShowcaseController::class, 'uploadImage'])
        ->middleware('throttle:30,60')->name('api.v1.profile.images.store');
    Route::delete('/images/{slot}', [\App\Http\Controllers\Api\ProfileShowcaseController::class, 'removeImage'])->name('api.v1.profile.images.destroy');
    Route::post('/stories', [\App\Http\Controllers\Api\ProfileShowcaseController::class, 'storeStory'])
        ->middleware('throttle:40,60')->name('api.v1.profile.stories.store');
    Route::delete('/stories/{storyId}', [\App\Http\Controllers\Api\ProfileShowcaseController::class, 'destroyStory'])->whereNumber('storyId')->name('api.v1.profile.stories.destroy');
    Route::post('/items', [\App\Http\Controllers\Api\ProfileShowcaseController::class, 'storeItem'])
        ->middleware('throttle:60,60')->name('api.v1.profile.items.store');
    Route::delete('/items/{itemId}', [\App\Http\Controllers\Api\ProfileShowcaseController::class, 'destroyItem'])->whereNumber('itemId')->name('api.v1.profile.items.destroy');
});
Route::get('/media/institution-documents/{institutionId}', [\App\Http\Controllers\Api\InstitutionDocumentController::class, 'show'])
    ->middleware('signed')
    ->whereNumber('institutionId')
    ->name('api.v1.media.institution_documents.view');
Route::get('/media/teacher-documents/{teacherId}/{slot}', [\App\Http\Controllers\Api\TeacherDocumentController::class, 'show'])
    ->middleware('signed')
    ->whereNumber('teacherId')
    ->whereIn('slot', ['id', 'proof'])
    ->name('api.v1.media.teacher_documents.view');

// Institution owner accounts (language schools and academies).
Route::middleware(['auth:sanctum', 'institution'])->prefix('institution')->group(function () {
    Route::get('/', [\App\Http\Controllers\Api\Institution\InstitutionController::class, 'show'])->name('api.v1.institution.show');
    Route::patch('/', [\App\Http\Controllers\Api\Institution\InstitutionController::class, 'update'])->name('api.v1.institution.update');
    Route::post('/id-document', [\App\Http\Controllers\Api\Institution\InstitutionController::class, 'uploadIdDocument'])
        ->middleware('throttle:10,60')
        ->name('api.v1.institution.id_document');

    Route::get('/members', [\App\Http\Controllers\Api\Institution\InstitutionMembersController::class, 'index'])->name('api.v1.institution.members.index');
    Route::post('/members', [\App\Http\Controllers\Api\Institution\InstitutionMembersController::class, 'store'])
        ->middleware('throttle:30,60')
        ->name('api.v1.institution.members.store');
    Route::patch('/members/{memberId}', [\App\Http\Controllers\Api\Institution\InstitutionMembersController::class, 'update'])
        ->whereNumber('memberId')->name('api.v1.institution.members.update');
    Route::delete('/members/{memberId}', [\App\Http\Controllers\Api\Institution\InstitutionMembersController::class, 'destroy'])
        ->whereNumber('memberId')->name('api.v1.institution.members.destroy');

    Route::get('/cohorts', [\App\Http\Controllers\Api\Institution\InstitutionCohortsController::class, 'index'])->name('api.v1.institution.cohorts.index');
    Route::post('/cohorts', [\App\Http\Controllers\Api\Institution\InstitutionCohortsController::class, 'store'])->name('api.v1.institution.cohorts.store');
    Route::get('/cohorts/{cohortId}', [\App\Http\Controllers\Api\Institution\InstitutionCohortsController::class, 'show'])
        ->whereNumber('cohortId')->name('api.v1.institution.cohorts.show');
    Route::patch('/cohorts/{cohortId}', [\App\Http\Controllers\Api\Institution\InstitutionCohortsController::class, 'update'])
        ->whereNumber('cohortId')->name('api.v1.institution.cohorts.update');
    Route::get('/cohorts/{cohortId}/speaking-report', [\App\Http\Controllers\Api\Institution\InstitutionCohortsController::class, 'speakingReport'])
        ->whereNumber('cohortId')->name('api.v1.institution.cohorts.speaking_report');

    Route::get('/earnings', [\App\Http\Controllers\Api\Institution\InstitutionEarningsController::class, 'index'])->name('api.v1.institution.earnings.index');
    Route::put('/payout-accounts', [\App\Http\Controllers\Api\Institution\InstitutionEarningsController::class, 'savePayoutAccounts'])->name('api.v1.institution.payout_accounts.save');
    Route::post('/payouts/request', [\App\Http\Controllers\Api\Institution\InstitutionEarningsController::class, 'requestPayout'])->middleware('throttle:10,1,payout')->name('api.v1.institution.payouts.request');
});

// A teacher's invitations from, and memberships in, institutions.
Route::middleware(['auth:sanctum', 'teacher'])->prefix('teacher/institutions')->group(function () {
    Route::get('/', [\App\Http\Controllers\Api\Teacher\TeacherInstitutionsController::class, 'index'])->name('api.v1.teacher.institutions.index');
    Route::post('/{membershipId}/accept', [\App\Http\Controllers\Api\Teacher\TeacherInstitutionsController::class, 'accept'])
        ->whereNumber('membershipId')->name('api.v1.teacher.institutions.accept');
    Route::post('/{membershipId}/decline', [\App\Http\Controllers\Api\Teacher\TeacherInstitutionsController::class, 'decline'])
        ->whereNumber('membershipId')->name('api.v1.teacher.institutions.decline');
    Route::post('/{membershipId}/leave', [\App\Http\Controllers\Api\Teacher\TeacherInstitutionsController::class, 'leave'])
        ->whereNumber('membershipId')->name('api.v1.teacher.institutions.leave');
});

// Called on every typed letter; many students can share one address.
Route::get('/search', \App\Http\Controllers\Api\SearchController::class)->middleware('throttle:900,1,search')->name('api.v1.search');
Route::get('/teachers', [TeacherPublicController::class, 'index'])->name('api.v1.teachers.index');
Route::get('/teachers/{teacherId}/public', [TeacherPublicController::class, 'show'])->name('api.v1.teachers.public');
Route::get('/courses', [PublicCourseController::class, 'index'])->name('api.v1.courses.index');
Route::get('/courses/{identifier}', [PublicCourseController::class, 'show'])->name('api.v1.courses.show');
Route::get('/cohorts', [CohortEnrollmentController::class, 'index'])->name('api.v1.cohorts.index');
Route::get('/cohorts/{id}/preview', [CohortEnrollmentController::class, 'preview'])->name('api.v1.cohorts.preview');

// Phase 5: Student Course & Cohort Enrollment & Learning Progress (Protected: auth:sanctum)
Route::middleware('auth:sanctum')->group(function () {
    Route::get('/student/dashboard', [\App\Http\Controllers\Api\Student\StudentDashboardController::class, 'index'])->name('api.v1.student.dashboard');
    Route::post('/courses/{courseId}/enroll', [\App\Http\Controllers\Api\StudentEnrollmentController::class, 'enroll'])->middleware('student')->name('api.v1.courses.enroll');
    Route::get('/student/courses', [\App\Http\Controllers\Api\StudentEnrollmentController::class, 'index'])->name('api.v1.student.courses.index');
    Route::post('/courses/{courseId}/progress', [\App\Http\Controllers\Api\StudentEnrollmentController::class, 'updateProgress'])->name('api.v1.courses.progress');

    // Teachers the student follows
    Route::middleware('student')->group(function () {
        Route::get('/student/followed-teachers', [\App\Http\Controllers\Api\Student\FollowedTeachersController::class, 'index'])->name('api.v1.student.followed_teachers.index');
        Route::post('/student/followed-teachers/{teacherId}', [\App\Http\Controllers\Api\Student\FollowedTeachersController::class, 'store'])->middleware('throttle:30,1,follow')->name('api.v1.student.followed_teachers.store');
        Route::delete('/student/followed-teachers/{teacherId}', [\App\Http\Controllers\Api\Student\FollowedTeachersController::class, 'destroy'])->middleware('throttle:30,1,follow')->name('api.v1.student.followed_teachers.destroy');
    });

    // Phase 1: Student Study Cohorts
    Route::get('/student/cohorts', [CohortEnrollmentController::class, 'myCohorts'])->name('api.v1.student.cohorts.index');
    Route::post('/student/cohorts/{id}/join', [CohortEnrollmentController::class, 'join'])->middleware('throttle:20,1,cohort-join')->name('api.v1.student.cohorts.join');
    Route::get('/student/join-requests', [CohortEnrollmentController::class, 'joinRequests'])->name('api.v1.student.join_requests.index');
    Route::delete('/student/cohorts/{id}/join-request', [CohortEnrollmentController::class, 'withdrawJoinRequest'])->whereNumber('id')->name('api.v1.student.cohorts.join_request.withdraw');

    // Free cohorts: answered by the cohort's teacher, or by the owner and managers of its institution.
    Route::get('/cohort-join-requests', [\App\Http\Controllers\Api\CohortJoinRequestController::class, 'index'])->name('api.v1.cohort_join_requests.index');
    Route::post('/cohort-join-requests/{joinRequest}/accept', [\App\Http\Controllers\Api\CohortJoinRequestController::class, 'accept'])->whereNumber('joinRequest')->name('api.v1.cohort_join_requests.accept');
    Route::post('/cohort-join-requests/{joinRequest}/reject', [\App\Http\Controllers\Api\CohortJoinRequestController::class, 'reject'])->whereNumber('joinRequest')->name('api.v1.cohort_join_requests.reject');
    Route::post('/cohorts/{cohort}/free-review', [\App\Http\Controllers\Api\FreeCohortController::class, 'request'])->whereNumber('cohort')->middleware('throttle:10,1,free-review')->name('api.v1.cohorts.free_review.request');
    Route::post('/cohorts/{cohort}/free-review/accept-terms', [\App\Http\Controllers\Api\FreeCohortController::class, 'acceptTerms'])->whereNumber('cohort')->name('api.v1.cohorts.free_review.accept_terms');
    Route::post('/student/photo', [\App\Http\Controllers\Api\Student\StudentPhotoController::class, 'store'])->middleware('throttle:20,60,student-photo')->name('api.v1.student.photo.store');
    Route::delete('/student/photo', [\App\Http\Controllers\Api\Student\StudentPhotoController::class, 'destroy'])->name('api.v1.student.photo.destroy');
    Route::get('/student/guardians', [\App\Http\Controllers\Api\Student\GuardianController::class, 'index'])->name('api.v1.student.guardians.index');
    Route::delete('/student/guardians/{guardianId}', [\App\Http\Controllers\Api\Student\GuardianController::class, 'destroy'])->whereNumber('guardianId')->name('api.v1.student.guardians.destroy');
    Route::get('/student/payment-account', \App\Http\Controllers\Api\Student\PaymentAccountController::class)->name('api.v1.student.payment_account');
    Route::post('/student/cohorts/{id}/subscribe-receipt', [CohortEnrollmentController::class, 'subscribeWithReceipt'])->middleware('throttle:10,1,receipt')->name('api.v1.student.cohorts.subscribe_receipt');
    Route::post('/student/sessions/{sessionId}/receipt', [\App\Http\Controllers\Api\Student\ProductReceiptController::class, 'extraSession'])->middleware('throttle:10,1,receipt')->name('api.v1.student.sessions.receipt');
    Route::post('/student/courses/{courseId}/receipt', [\App\Http\Controllers\Api\Student\ProductReceiptController::class, 'course'])->whereNumber('courseId')->middleware('throttle:10,1,receipt')->name('api.v1.student.courses.receipt');
    Route::delete('/student/cohorts/{id}/leave', [CohortEnrollmentController::class, 'leave'])->name('api.v1.student.cohorts.leave');

    // Real-Time Cohort Chat & Social Read Receipts
    Route::get('/cohorts/chats', [\App\Http\Controllers\Api\CohortChatController::class, 'rooms'])->name('api.v1.cohorts.chats.rooms');
    Route::prefix('cohorts/{cohortIdentifier}/chat')->group(function () {
        Route::get('/messages', [\App\Http\Controllers\Api\CohortChatController::class, 'index'])->name('api.v1.cohorts.chat.index');
        Route::post('/messages', [\App\Http\Controllers\Api\CohortChatController::class, 'store'])
            ->middleware('throttle:chat-flood')
            ->name('api.v1.cohorts.chat.store');
        Route::get('/messages/{messageId}/readers', [\App\Http\Controllers\Api\CohortChatController::class, 'readers'])->name('api.v1.cohorts.chat.readers');
        Route::post('/messages/{messageId}/read', [\App\Http\Controllers\Api\CohortChatController::class, 'markRead'])->name('api.v1.cohorts.chat.read');
        Route::post('/messages/{messageId}/react', [\App\Http\Controllers\Api\CohortChatController::class, 'toggleReaction'])->name('api.v1.cohorts.chat.react');
        Route::post('/messages/{messageId}/pin', [\App\Http\Controllers\Api\CohortChatController::class, 'togglePin'])->name('api.v1.cohorts.chat.pin');
    });

    // Phase 3: Student Protected Library Access (Recordings & Materials)
    Route::get('/student/cohorts/{id}/library', [\App\Http\Controllers\Api\Student\CohortLibraryController::class, 'index'])->name('api.v1.student.cohorts.library.index');
    Route::get('/student/cohorts/{id}/sessions', [\App\Http\Controllers\Api\Student\CohortLibraryController::class, 'sessions'])->name('api.v1.student.cohorts.sessions.index');
    Route::get('/student/recordings/{id}/stream', [\App\Http\Controllers\Api\Student\CohortLibraryController::class, 'streamRecording'])->name('api.v1.student.recordings.stream');
    Route::get('/student/materials/{id}/access', [\App\Http\Controllers\Api\Student\CohortLibraryController::class, 'downloadMaterial'])->name('api.v1.student.materials.access');

    // Phase 6: Student Exam Simulation History
    Route::get('/student/exam-simulations', [ExamBankController::class, 'mySimulations'])->name('api.v1.student.simulations.index');
});

// Phase 6: Algerian National Exam Bank & Timed Simulations Engine (BEM & BAC)
Route::prefix('exams')->group(function () {
    Route::get('/', [ExamBankController::class, 'index'])->name('api.v1.exams.index');
    Route::get('/subjects', [ExamBankController::class, 'subjects'])->name('api.v1.exams.subjects');
    Route::get('/{id}', [ExamBankController::class, 'show'])->name('api.v1.exams.show');

    // Protected student mock simulation lifecycle
    Route::middleware('auth:sanctum')->group(function () {
        Route::post('/{id}/simulations/start', [ExamBankController::class, 'startSimulation'])->name('api.v1.exams.simulations.start');
        Route::put('/simulations/{simulationId}/progress', [ExamBankController::class, 'updateSimulationProgress'])->name('api.v1.exams.simulations.progress');
        Route::post('/simulations/{simulationId}/finish', [ExamBankController::class, 'finishSimulation'])->name('api.v1.exams.simulations.finish');
    });
});

// Phase 6: Parent Portal & Guardian Oversight Engine (Protected: auth:sanctum + parent)
Route::middleware(['auth:sanctum', 'parent'])->prefix('parent')->group(function () {
    Route::post('/link-child', [ParentOversightController::class, 'linkChild'])->middleware('throttle:10,1,link-child')->name('api.v1.parent.link_child');
    Route::get('/children', [ParentOversightController::class, 'getChildren'])->name('api.v1.parent.children.index');
    Route::get('/children/{studentId}/academics', [ParentOversightController::class, 'getAcademics'])->name('api.v1.parent.children.academics');
    Route::get('/children/{studentId}/attendance', [ParentOversightController::class, 'getAttendance'])->name('api.v1.parent.children.attendance');
    Route::get('/children/{studentId}/schedule', [ParentOversightController::class, 'getSchedule'])->name('api.v1.parent.children.schedule');
    Route::get('/children/{studentId}/notes', [ParentOversightController::class, 'getNotes'])->name('api.v1.parent.children.notes.index');
    Route::post('/children/{studentId}/notes', [ParentOversightController::class, 'storeNote'])->name('api.v1.parent.children.notes.store');
    Route::put('/notes/{noteId}/acknowledge', [ParentOversightController::class, 'acknowledgeNote'])->name('api.v1.parent.notes.acknowledge');
});

// Phase 7: Course Checkout, Payment Gateway & Student Invoices (Protected: auth:sanctum)
Route::middleware('auth:sanctum')->group(function () {
    Route::get('/checkout/intent/{courseId}', [CheckoutController::class, 'getIntent'])->name('api.v1.checkout.intent');
    Route::post('/checkout/charge/{courseId}', [CheckoutController::class, 'processCharge'])->middleware(['student', 'throttle:10,1,checkout'])->name('api.v1.checkout.charge');
    Route::post('/checkout/voucher/{courseId}', [CheckoutController::class, 'redeemVoucher'])->middleware(['student', 'throttle:10,1,checkout'])->name('api.v1.checkout.voucher');
    Route::get('/student/orders', [CheckoutController::class, 'getStudentOrders'])->name('api.v1.student.orders.index');
    Route::get('/student/credits', [\App\Http\Controllers\Api\CreditLedgerController::class, 'index'])->name('api.v1.student.credits.index');
});

// Phase 7: Teacher Earnings & Revenue Disbursements (Protected: auth:sanctum + teacher)
Route::middleware(['auth:sanctum', 'teacher'])->prefix('teacher')->group(function () {
    Route::get('/earnings', [TeacherEarningsController::class, 'index'])->name('api.v1.teacher.earnings.index');
    Route::put('/payout-accounts', [TeacherEarningsController::class, 'savePayoutAccounts'])->name('api.v1.teacher.payout_accounts.save');
    Route::post('/payouts/request', [TeacherEarningsController::class, 'requestPayout'])->middleware('throttle:10,1,payout')->name('api.v1.teacher.payouts.request');
});

// Phase 8: Interactive Whiteboard & Screen Sharing Engine
// Reads are participant-only (lecture notes of minors' sessions are not public).
Route::middleware('auth:sanctum')->prefix('sessions/{sessionId}/whiteboard')->group(function () {
    Route::get('/latest', [\App\Http\Controllers\Api\WhiteboardSnapshotController::class, 'getLatest'])->name('api.v1.sessions.whiteboard.latest');
    Route::get('/history', [\App\Http\Controllers\Api\WhiteboardSnapshotController::class, 'history'])->name('api.v1.sessions.whiteboard.history');
    Route::post('/snapshots', [\App\Http\Controllers\Api\WhiteboardSnapshotController::class, 'store'])->middleware('throttle:30,1,whiteboard')->name('api.v1.sessions.whiteboard.store');
});

// Admin Control Panel (Protected: auth:sanctum + admin)
Route::middleware(['auth:sanctum', 'admin'])->prefix('admin')->group(function () {
    Route::get('/dashboard', [\App\Http\Controllers\Api\Admin\AdminDashboardController::class, 'index'])->name('api.v1.admin.dashboard')->middleware('admin.can:dashboard.view');
    Route::get('/telemetry', [\App\Http\Controllers\Api\Admin\AdminDashboardController::class, 'telemetry'])->name('api.v1.admin.telemetry')->middleware('admin.can:dashboard.view');
    Route::get('/teachers/verifications', [TeacherVerificationAdminController::class, 'index'])->name('api.v1.admin.teachers.verifications')->middleware('admin.can:teachers.view');
    Route::post('/teachers/{id}/verify', [TeacherVerificationAdminController::class, 'approve'])->name('api.v1.admin.teachers.verify')->middleware('admin.can:teachers.approve');
    Route::post('/teachers/{id}/reject', [TeacherVerificationAdminController::class, 'reject'])->name('api.v1.admin.teachers.reject')->middleware('admin.can:teachers.approve');
    Route::get('/institutions', [\App\Http\Controllers\Api\Admin\InstitutionAdminController::class, 'index'])->name('api.v1.admin.institutions.index')->middleware('admin.can:institutions.view');
    Route::post('/institutions/{id}/approve', [\App\Http\Controllers\Api\Admin\InstitutionAdminController::class, 'approve'])->whereNumber('id')->name('api.v1.admin.institutions.approve')->middleware('admin.can:institutions.approve');
    Route::post('/institutions/{id}/reject', [\App\Http\Controllers\Api\Admin\InstitutionAdminController::class, 'reject'])->whereNumber('id')->name('api.v1.admin.institutions.reject')->middleware('admin.can:institutions.approve');
    Route::post('/institutions/{id}/suspend', [\App\Http\Controllers\Api\Admin\InstitutionAdminController::class, 'suspend'])->whereNumber('id')->name('api.v1.admin.institutions.suspend')->middleware('admin.can:institutions.suspend');
    Route::post('/institutions/{id}/reinstate', [\App\Http\Controllers\Api\Admin\InstitutionAdminController::class, 'reinstate'])->whereNumber('id')->name('api.v1.admin.institutions.reinstate')->middleware('admin.can:institutions.suspend');
    Route::get('/payouts', [\App\Http\Controllers\Api\Admin\AdminDashboardController::class, 'payouts'])->name('api.v1.admin.payouts.index')->middleware('admin.can:payouts.view');
    Route::post('/payouts/{id}/approve', [\App\Http\Controllers\Api\Admin\AdminDashboardController::class, 'approvePayout'])->name('api.v1.admin.payouts.approve')->middleware('admin.can:payouts.approve');
    Route::post('/payouts/{id}/reject', [\App\Http\Controllers\Api\Admin\AdminDashboardController::class, 'rejectPayout'])->name('api.v1.admin.payouts.reject')->middleware('admin.can:payouts.approve');
    Route::get('/receipts', [\App\Http\Controllers\Api\Admin\AdminDashboardController::class, 'receipts'])->name('api.v1.admin.receipts.index')->middleware('admin.can:receipts.view');
    Route::post('/receipts/{id}/approve', [\App\Http\Controllers\Api\Admin\AdminDashboardController::class, 'approveReceipt'])->name('api.v1.admin.receipts.approve')->middleware('admin.can:receipts.approve');
    Route::post('/receipts/{id}/reject', [\App\Http\Controllers\Api\Admin\AdminDashboardController::class, 'rejectReceipt'])->name('api.v1.admin.receipts.reject')->middleware('admin.can:receipts.approve');
});

// Real-Time Notification & Live Class Alerts Engine (Protected: auth:sanctum)
Route::middleware('auth:sanctum')->prefix('notifications')->group(function () {
    Route::get('/', [\App\Http\Controllers\Api\NotificationController::class, 'index'])->name('api.v1.notifications.index');
    Route::post('/{id}/read', [\App\Http\Controllers\Api\NotificationController::class, 'markAsRead'])->name('api.v1.notifications.read');
    Route::post('/read-all', [\App\Http\Controllers\Api\NotificationController::class, 'markAllAsRead'])->name('api.v1.notifications.read_all');
    Route::delete('/read', [\App\Http\Controllers\Api\NotificationController::class, 'clearRead'])->name('api.v1.notifications.clear_read');
    Route::delete('/{id}', [\App\Http\Controllers\Api\NotificationController::class, 'destroy'])->whereNumber('id')->name('api.v1.notifications.destroy');
});

// Push notification devices (Firebase Cloud Messaging tokens)
Route::middleware(['auth:sanctum', 'throttle:30,1'])->prefix('devices')->group(function () {
    Route::post('/', [\App\Http\Controllers\Api\DeviceTokenController::class, 'store'])->name('api.v1.devices.store');
    Route::delete('/', [\App\Http\Controllers\Api\DeviceTokenController::class, 'destroy'])->name('api.v1.devices.destroy');
    Route::post('/unregister', [\App\Http\Controllers\Api\DeviceTokenController::class, 'destroy'])->name('api.v1.devices.unregister');

    // iPhone home-screen app and browsers (standard web push)
    Route::get('/web-key', [\App\Http\Controllers\Api\WebPushController::class, 'key'])->name('api.v1.devices.web_key');
    Route::post('/web', [\App\Http\Controllers\Api\WebPushController::class, 'store'])->name('api.v1.devices.web.store');
    Route::post('/web/unregister', [\App\Http\Controllers\Api\WebPushController::class, 'destroy'])->name('api.v1.devices.web.unregister');
});

Route::middleware('auth:sanctum')->post('/sessions/{sessionId}/notify-live', [\App\Http\Controllers\Api\NotificationController::class, 'broadcastSessionLive'])->name('api.v1.sessions.notify_live');


