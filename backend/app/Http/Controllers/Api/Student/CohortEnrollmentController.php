<?php

namespace App\Http\Controllers\Api\Student;

use App\Http\Controllers\Controller;
use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\Order;
use App\Models\StudyCohort;
use App\Support\TeachingTracks;
use App\Services\BilingualTaxonomyService;
use App\Http\Requests\Payment\SubmitReceiptRequest;
use App\Services\Admin\AdminActionException;
use App\Services\CacheManagerService;
use App\Services\Cohorts\SubscriptionActivator;
use App\Services\Payments\PaidProduct;
use App\Services\Payments\ReceiptSubmissionService;
use App\Support\ReceiptResponse;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;

class CohortEnrollmentController extends Controller
{
    /**
     * Search and discover study cohorts.
     */
    public function index(Request $request): JsonResponse
    {
        $request->validate([
            'track' => ['nullable', 'string', 'in:all,' . implode(',', TeachingTracks::ALL)],
            'language' => ['nullable', 'string', 'max:10'],
            'cefr_level' => ['nullable', 'string', 'in:' . implode(',', TeachingTracks::CEFR_LEVELS)],
            'field' => ['nullable', 'string', 'max:40'],
            'institution_id' => ['nullable', 'integer', 'min:1'],
        ]);

        $query = StudyCohort::where('is_active', true)
            ->with([
                'teacher:id,name,teacher_id,is_verified,verification_status,wilaya,teaching_levels,teaching_years,teaching_subjects',
                'teacher.teacherPlatform:id,user_id,headline,bio,settings',
                'institution:id,name,slug,type,status',
            ]);

        // Branches: school support is what the existing apps list; languages and academies are
        // asked for explicitly. A teacher's or an institution's page shows all their cohorts.
        $track = $request->query('track');
        if ($track === null && ! $request->filled('teacher_id') && ! $request->filled('institution_id')) {
            $track = TeachingTracks::SCHOOL;
        }
        if ($track !== null && $track !== 'all') {
            $query->where('track', $track);
        }
        // An institution's cohorts are listed only while the institution is approved.
        $query->where(fn ($q) => $q->whereNull('institution_id')
            ->orWhereHas('institution', fn ($i) => $i->where('status', \App\Models\Institution::STATUS_APPROVED)));

        if ($request->filled('language')) {
            $query->where('language', $request->query('language'));
        }
        if ($request->filled('cefr_level')) {
            $query->where('cefr_level', $request->query('cefr_level'));
        }
        if ($request->filled('field')) {
            $query->where('field', $request->query('field'));
        }
        if ($request->filled('institution_id')) {
            $query->where('institution_id', (int) $request->query('institution_id'));
        }

        if ($request->filled('academic_level')) {
            $lvl = mb_strtolower(trim((string) $request->query('academic_level')));
            $query->whereRaw('LOWER(academic_level) LIKE ?', ['%' . $lvl . '%']);
        }

        if ($request->filled('stream')) {
            $streamVariants = BilingualTaxonomyService::expandSearchVariants((string) $request->query('stream'));
            $query->where(function ($q) use ($streamVariants) {
                foreach ($streamVariants as $variant) {
                    $q->orWhereRaw('LOWER(COALESCE(stream, \'\')) LIKE ?', ['%' . mb_strtolower($variant) . '%']);
                }
            });
        }

        if ($request->filled('subject')) {
            $subjectVariants = BilingualTaxonomyService::expandSearchVariants((string) $request->query('subject'));
            $query->where(function ($q) use ($subjectVariants) {
                foreach ($subjectVariants as $variant) {
                    $q->orWhereRaw('LOWER(subject) LIKE ?', ['%' . mb_strtolower($variant) . '%']);
                }
            });
        }

        if ($request->filled('teacher_id')) {
            $query->where('teacher_id', $request->query('teacher_id'));
        }

        if ($request->filled('wilaya')) {
            $wilaya = (int) $request->query('wilaya');
            $query->whereHas('teacher', fn ($q) => $q->where('wilaya', $wilaya));
        }

        if ($request->filled('search')) {
            $searchRaw = trim((string) $request->query('search'));
            $variants = array_slice(BilingualTaxonomyService::expandSearchVariants($searchRaw), 0, 8);
            $query->where(function ($q) use ($variants) {
                foreach ($variants as $variant) {
                    $searchTerm = '%' . mb_strtolower($variant) . '%';
                    $q->orWhereRaw('LOWER(name) LIKE ?', [$searchTerm])
                      ->orWhereRaw('LOWER(subject) LIKE ?', [$searchTerm])
                      ->orWhereRaw('LOWER(COALESCE(stream, \'\')) LIKE ?', [$searchTerm])
                      ->orWhereRaw('LOWER(academic_level) LIKE ?', [$searchTerm])
                      ->orWhereRaw('LOWER(COALESCE(description, \'\')) LIKE ?', [$searchTerm])
                      ->orWhereHas('teacher', fn ($t) => $t->whereRaw('LOWER(name) LIKE ?', [$searchTerm]));
                }
            });
        }

        $cohorts = $query->orderByDesc('created_at')->paginate($request->query('per_page', 20));
        $cohorts->getCollection()->append('offers');

        return response()->json([
            'status' => 'success',
            'data' => $cohorts->items(),
            'meta' => [
                'current_page' => $cohorts->currentPage(),
                'last_page' => $cohorts->lastPage(),
                'total' => $cohorts->total(),
            ],
        ]);
    }

    /**
     * List all cohorts the student is currently enrolled in.
     */
    public function myCohorts(Request $request): JsonResponse
    {
        $student = $request->user();
        $now = now();

        $cohorts = $student->enrolledCohorts()
            ->with([
                'teacher:id,name,teacher_id,is_verified,verification_status,wilaya',
                'sessions' => fn ($q) => $q->whereIn('status', [
                    ClassroomSession::STATUS_ACTIVE,
                    ClassroomSession::STATUS_SCHEDULED,
                ])->orderBy('scheduled_at'),
            ])
            ->get()
            ->each(function ($cohort) use ($now) {
                $cohort->setRelation(
                    'sessions',
                    $cohort->sessions->filter(fn (ClassroomSession $s) => $s->isStillUpcomingOrLive($now))->values()
                );
            });

        return response()->json([
            'status' => 'success',
            'data' => $cohorts,
        ]);
    }

    /**
     * Student joins a study cohort.
     */
    public function join(int $id, Request $request, SubscriptionActivator $subscriptions): JsonResponse
    {
        $student = $request->user();

        if ($student->role !== 'student') {
            return response()->json([
                'status' => 'error',
                'message' => 'فقط حسابات التلاميذ يمكنها الانضمام إلى الأفواج التعليمية',
            ], 403);
        }

        $cohort = StudyCohort::where('is_active', true)->findOrFail($id);
        if ($cohort->belongsToInstitution() && ! $cohort->institution?->isApproved()) {
            return response()->json([
                'status' => 'error',
                'message' => 'المؤسسة صاحبة هذا الفوج غير متاحة حالياً.',
            ], 422);
        }

        $validated = $request->validate([
            'package_type' => ['nullable', 'string', Rule::in(StudyCohort::PACKAGES)],
        ]);

        // Older apps always ask for the bundle of a free cohort, even when it has live sessions only.
        $asked = $validated['package_type'] ?? null;
        $packageType = $this->chosenPackage($cohort, $asked !== null && $cohort->isFree() && ! $cohort->sellsPackage($asked) ? null : $asked);

        $pricing = $cohort->resolvePackagePricing($packageType);

        // Paid packages must go through the receipt verification flow (subscribe-receipt + admin approval).
        // Direct join is reserved for genuinely free cohorts so no access or teacher earnings are granted unpaid.
        if ((float) $pricing['gross_amount'] > 0) {
            return response()->json([
                'status' => 'error',
                'message' => 'هذا الفوج مدفوع. يرجى إرسال وصل الدفع (بريدي موب / CCP) ليتم تفعيل اشتراكك بعد مصادقة الإدارة.',
                'requires_payment' => true,
                'amount_dzd' => (float) $pricing['gross_amount'],
                'package_type' => $pricing['package_type'],
            ], 402);
        }

        $member = DB::transaction(function () use ($cohort, $student, $pricing, $subscriptions) {
            $cohort = StudyCohort::whereKey($cohort->id)->lockForUpdate()->firstOrFail();
            $current = CohortMember::where('cohort_id', $cohort->id)->where('student_id', $student->id)->where('status', 'active')->first();
            if ($current && ! $subscriptions->bringsSomethingNew($current, $pricing)) {
                throw new AdminActionException('أنت مسجل بالفعل في هذا الفوج التعليمي');
            }
            if (! $current && $cohort->isFull()) {
                throw new AdminActionException('عذراً، هذا الفوج ممتلئ حالياً');
            }

            return $subscriptions->activate($cohort, $student->id, $pricing);
        });

        $cache = app(CacheManagerService::class);
        $cache->invalidateTeacher($cohort->teacher_id);
        $cache->invalidateStudent($student->id);

        return response()->json([
            'status' => 'success',
            'message' => 'تم الانضمام إلى الفوج بنجاح! مرحباً بك',
            'pricing_breakdown' => $pricing,
            'membership' => $member,
            'data' => $cohort->fresh(['teacher:id,name,teacher_id,is_verified', 'sessions']),
        ], 201);
    }

    /**
     * Student leaves a cohort.
     */
    public function leave(int $id, Request $request): JsonResponse
    {
        $student = $request->user();
        $cohort = StudyCohort::findOrFail($id);

        $deleted = CohortMember::where('cohort_id', $cohort->id)
            ->where('student_id', $student->id)
            ->delete();

        if (! $deleted) {
            return response()->json([
                'status' => 'error',
                'message' => 'أنت لست مسجلاً في هذا الفوج',
            ], 404);
        }

        $cohort->recalculateEnrolledCount();

        return response()->json([
            'status' => 'success',
            'message' => 'تمت مغادرة الفوج بنجاح',
        ]);
    }

    /**
     * Public safe preview of a study cohort & its teacher showcase.
     * Exposes teacher profile, curriculum pricing, session quota & schedule summary ONLY —
     * strictly omits cohort chat, live stream tokens/URLs, and enrolled students list.
     */
    public function preview(int $id): JsonResponse
    {
        $cohort = StudyCohort::where('is_active', true)
            ->with([
                'teacher:id,name,teacher_id,is_verified,verification_status,wilaya,teaching_levels,teaching_years,teaching_subjects',
                'teacher.teacherPlatform:id,user_id,headline,bio,settings',
            ])
            ->findOrFail($id);

        $teacher = $cohort->teacher;
        $platform = $teacher?->teacherPlatform;
        $settings = $platform?->settings ?? [];
        $wilayaInfo = BilingualTaxonomyService::resolveWilaya($teacher?->wilaya ?? 16);

        $now = now();
        $upcomingPreviewSessions = ClassroomSession::where('cohort_id', $cohort->id)
            ->whereIn('status', [ClassroomSession::STATUS_SCHEDULED, ClassroomSession::STATUS_ACTIVE])
            ->orderBy('scheduled_at', 'asc')
            ->get(['id', 'title', 'session_number', 'session_category', 'extra_price_dzd', 'scheduled_at', 'status', 'settings'])
            ->filter(fn (ClassroomSession $s) => $s->isStillUpcomingOrLive($now))
            ->take(12)
            ->map(fn ($s) => [
                'title' => $s->title,
                'session_number' => $s->session_number,
                'session_category' => $s->session_category ?? ClassroomSession::CATEGORY_REGULAR,
                'extra_price_dzd' => (float) ($s->extra_price_dzd ?? 0),
                'scheduled_at' => $s->scheduled_at?->toIso8601String(),
                'status' => $s->isEffectivelyLive($now) ? ClassroomSession::STATUS_ACTIVE : ClassroomSession::STATUS_SCHEDULED,
            ])->values();

        return response()->json([
            'status' => 'success',
            'data' => [
                'cohort' => [
                    'id' => $cohort->id,
                    'cohort_code' => $cohort->cohort_code,
                    'name' => $cohort->name,
                    'subject' => $cohort->subject,
                    'academic_level' => $cohort->academic_level,
                    'stream' => $cohort->stream,
                    'description' => $cohort->description,
                    'schedule' => $cohort->schedule ?? [],
                    'max_students' => (int) $cohort->max_students,
                    'enrolled_count' => (int) $cohort->enrolled_count,
                    'available_seats' => max(0, (int) $cohort->max_students - (int) $cohort->enrolled_count),
                    'offers' => $cohort->offers(),
                    'live_sessions_price' => (float) $cohort->live_sessions_price,
                    'library_price' => (float) $cohort->library_price,
                    'bundle_price' => (float) $cohort->bundle_price,
                    'include_library' => (bool) $cohort->include_library,
                    'included_sessions_count' => (int) ($cohort->included_sessions_count ?? 8),
                    'extra_sessions_count' => (int) ($cohort->extra_sessions_count ?? 0),
                    'extra_sessions_is_paid' => (bool) ($cohort->extra_sessions_is_paid ?? false),
                    'extra_session_price_dzd' => (float) ($cohort->extra_session_price_dzd ?? 0.0),
                    'upcoming_sessions_preview' => $upcomingPreviewSessions,
                    'access_restricted' => [
                        'chat_hidden' => true,
                        'live_stream_hidden' => true,
                        'members_list_hidden' => true,
                    ],
                ],
                'teacher' => $teacher ? [
                    'id' => $teacher->id,
                    'teacher_id' => $teacher->teacher_id,
                    'name' => $teacher->name,
                    'is_verified' => (bool) $teacher->is_verified,
                    'wilaya' => $teacher->wilaya,
                    'wilaya_ar' => $wilayaInfo['arabic'] ?? 'الجزائر',
                    'headline' => $platform?->headline ?? 'أستاذ معتمد في منصة Pindo Future',
                    'bio' => $platform?->bio ?? '',
                    'years_of_experience' => $settings['years_of_experience'] ?? 0,
                    'avatar_url' => $settings['avatar_url'] ?? null,
                    'teaching_levels' => $teacher->teaching_levels ?? [],
                    'teaching_years' => $teacher->teaching_years ?? [],
                    'teaching_subjects' => $teacher->teaching_subjects ?? [],
                    'student_achievements' => $settings['student_achievements'] ?? [],
                    'workplaces' => $settings['workplaces'] ?? [],
                    'cover_image_url' => $settings['cover_image_url'] ?? null,
                    'showcase' => app(\App\Services\Profiles\ProfileShowcaseService::class)
                        ->showcase(\App\Services\Profiles\ProfileOwner::teacher($teacher)),
                ] : null,
            ],
        ]);
    }

    /**
     * Payment receipt (BaridiMob / CCP) for one of the cohort's offers. Nothing opens until an
     * admin approves it.
     */
    public function subscribeWithReceipt(int $id, SubmitReceiptRequest $request, ReceiptSubmissionService $receipts): JsonResponse
    {
        $student = $request->user();
        $validated = $request->validated();
        $cohort = StudyCohort::where('is_active', true)->findOrFail($id);
        if ($cohort->belongsToInstitution() && ! $cohort->institution?->isApproved()) {
            throw new AdminActionException('المؤسسة صاحبة هذا الفوج غير متاحة حالياً.');
        }

        $packageType = $this->chosenPackage($cohort, $validated['package_type'] ?? null);
        $product = PaidProduct::cohortOffer($cohort, $packageType, isset($validated['shown_price']) ? (float) $validated['shown_price'] : null);
        if ($product->price() <= 0) {
            throw new AdminActionException('هذا العرض مجاني. انضم إليه مباشرة دون وصل.');
        }
        if ($cohort->isFull() && ! $cohort->hasStudent($student->id)) {
            throw new AdminActionException('عذراً، هذا الفوج ممتلئ حالياً');
        }

        return ReceiptResponse::sent($receipts->submit($student, $product, $request->file('receipt'), $validated));
    }

    /** The offer asked for; without one, everything together or the only offer there is. */
    private function chosenPackage(StudyCohort $cohort, ?string $asked): string
    {
        $package = $asked
            ?? collect([StudyCohort::PACKAGE_FULL_BUNDLE, StudyCohort::PACKAGE_LIVE_ONLY, StudyCohort::PACKAGE_LIBRARY_ONLY])->first(fn ($p) => $cohort->sellsPackage($p))
            ?? StudyCohort::PACKAGE_FULL_BUNDLE;
        if (! $cohort->sellsPackage($package)) {
            $sold = collect(StudyCohort::PACKAGES)->filter(fn ($p) => $cohort->sellsPackage($p))
                ->map(fn ($p) => Order::PRODUCT_LABELS[$p] . ' (' . number_format($cohort->priceOf($p), 0, '.', ' ') . ' دج)')->implode('، ');
            throw new AdminActionException(Order::PRODUCT_LABELS[$package] . ": عرض غير متاح في هذا الفوج. المتاح: {$sold}.");
        }

        return $package;
    }
}
