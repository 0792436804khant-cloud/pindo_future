<?php

namespace App\Http\Controllers\Web;

use App\Http\Controllers\Controller;
use App\Models\ExamPaper;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\AndroidReleaseService;
use App\Support\FileDelivery;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\File;
use Illuminate\View\View;
use Symfony\Component\HttpFoundation\Response;

class SiteWebController extends Controller
{
    /**
     * Official Pindo Future Public Website (SiteWeb).
     * Core Theme: "مستقبل التعليم في الجزائر | Future Generation of Education DZ".
     */
    public function home(Request $request, AndroidReleaseService $releases): View|RedirectResponse
    {
        // A browser notification clicked while the web app was closed opens "/?notification_id=..."
        // (fixed in the notifications service worker). Send it to the app, which reads the query.
        if ($request->filled('notification_id')) {
            return redirect('/app/?'.http_build_query($request->only([
                'notification_id', 'notification_payload', 'notification_action', 'notification_reply',
            ])));
        }

        $dbOnline = true;
        try {
            DB::connection()->getPdo();
        } catch (\Throwable $e) {
            $dbOnline = false;
        }

        $examPapers = collect();
        $activeCohortsCount = 0;
        $verifiedTeachersCount = 0;
        $totalExamsCount = 0;

        if ($dbOnline) {
            try {
                $examPapers = ExamPaper::where('is_published', true)
                    ->orderByDesc('year')
                    ->limit(6)
                    ->get(['id', 'exam_code', 'title', 'cycle', 'stream', 'subject_name_ar', 'year', 'duration_minutes', 'coefficient']);
                $totalExamsCount = ExamPaper::where('is_published', true)->count();
                $activeCohortsCount = StudyCohort::openToStudents()->count();
                $verifiedTeachersCount = User::where('role', Role::TEACHER)
                    ->where('is_verified', true)
                    ->count();
            } catch (\Throwable $e) {
                // Keep defaults cleanly if schema is initializing
            }
        }

        $apkRelease = $releases->current();
        $apkAvailable = $apkRelease['available'];
        $apkSizeMb = $apkRelease['size_mb'] ?? 101.0;

        return view('site.home', [
            'dbOnline' => $dbOnline,
            'examPapers' => $examPapers,
            'totalExamsCount' => $totalExamsCount,
            'activeCohortsCount' => $activeCohortsCount,
            'verifiedTeachersCount' => $verifiedTeachersCount,
            'apkAvailable' => $apkAvailable,
            'apkSizeMb' => $apkSizeMb,
            'apkVersionName' => $apkRelease['version_name'],
        ]);
    }

    /**
     * Public Teacher Showcase Deep-Link Landing Page (/teacher/{teacherId}).
     */
    public function teacherShowcase(string $teacherId): View
    {
        $teacher = User::where('role', Role::TEACHER)
            ->where('teacher_id', $teacherId)
            ->with(['teacherPlatform'])
            ->first();

        $cohorts = $teacher
            ? StudyCohort::where('teacher_id', $teacher->id)
                ->listed()
                ->orderByDesc('created_at')
                ->get()
                ->map(fn (StudyCohort $c) => $c->asSeenByStudents())
            : collect();

        return view('site.teacher', [
            'teacher' => $teacher,
            'teacherId' => $teacherId,
            'cohorts' => $cohorts,
        ]);
    }

    /**
     * Apple App Store & Google Play Compliant Privacy Policy Page.
     */
    public function privacy(): View
    {
        return view('site.privacy');
    }

    /**
     * How to download and install the Android app, with help for each way it can fail on a phone.
     */
    public function download(AndroidReleaseService $releases): View
    {
        return view('site.download', ['release' => $releases->current()]);
    }

    /**
     * Direct Signed Android APK Download Endpoint.
     */
    public function downloadAndroid(Request $request, AndroidReleaseService $releases): Response
    {
        $apkPath = $releases->apkPath();

        if (!File::exists($apkPath)) {
            return redirect('/#download')->with('download_notice', 'حزمة الأندرويد قيد التجهيز على الخادم، يمكنك استخدام نسخة الويب المباشرة الآن.');
        }

        $versionName = $releases->current()['version_name'] ?? '1.0';

        // no-cache: a phone that downloaded an older APK must not be handed that copy again.
        return FileDelivery::send($request, $apkPath, [
            'Content-Disposition' => 'attachment; filename="PindoFuture-v'.$versionName.'.apk"',
            'Content-Type' => 'application/vnd.android.package-archive',
            'Cache-Control' => 'no-cache, must-revalidate',
        ]);
    }
}
