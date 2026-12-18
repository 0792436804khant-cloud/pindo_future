<?php

namespace App\Services\Institutions;

use App\Models\AppNotification;
use App\Models\Institution;
use App\Models\InstitutionMember;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\TeacherEarning;
use App\Models\User;
use App\Support\TeachingTracks;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Facades\URL;

/** A language school or academy: creation at registration, profile, the owner's ID card, summaries. */
class InstitutionService
{
    /** ID cards live on the public volume (persistent) but nginx refuses this folder; served only signed. */
    public const ID_DOCUMENT_DIR = 'institution_ids';

    public const TYPE_LABELS = [
        Institution::TYPE_LANGUAGE_SCHOOL => 'مدرسة لغات',
        Institution::TYPE_ACADEMY => 'أكاديمية',
    ];

    public const STATUS_LABELS = [
        Institution::STATUS_PENDING => 'قيد المراجعة',
        Institution::STATUS_APPROVED => 'مقبولة',
        Institution::STATUS_REJECTED => 'مرفوضة',
        Institution::STATUS_SUSPENDED => 'معلّقة',
    ];

    /** Called inside the registration transaction for an `institution` account. */
    public function createForOwner(User $owner, array $data): Institution
    {
        return Institution::create([
            'owner_id' => $owner->id,
            'type' => $data['institution_type'],
            'name' => trim($data['institution_name']),
            'wilaya' => $data['wilaya'] ?? null,
            'city' => isset($data['city']) ? trim($data['city']) : null,
            'phone' => $owner->phone,
            'status' => Institution::STATUS_PENDING,
        ]);
    }

    /** How many specialties an institution lists on its page. */
    public const MAX_SPECIALTIES = 20;

    /** Fields the owner edits on the public profile. */
    public const PROFILE_FIELDS = [
        'name', 'description', 'headline', 'specialties', 'years_of_experience', 'wilaya', 'city', 'address', 'phone',
        'website_url', 'facebook_url', 'instagram_url', 'youtube_url', 'telegram_url',
    ];

    public function updateProfile(Institution $institution, array $data): Institution
    {
        $fields = array_intersect_key($data, array_flip(self::PROFILE_FIELDS));
        if (array_key_exists('specialties', $fields)) {
            $fields['specialties'] = $this->cleanSpecialties($fields['specialties']);
        }
        $institution->update($fields);

        return $institution->refresh();
    }

    /**
     * Trimmed, without blanks or repeats (case ignored), in the owner's order. Empty means none.
     *
     * @return list<string>|null
     */
    private function cleanSpecialties(?array $items): ?array
    {
        $seen = [];
        $clean = [];
        foreach ($items ?? [] as $item) {
            $name = trim(preg_replace('/\s+/u', ' ', (string) $item));
            $key = mb_strtolower($name);
            if ($name === '' || isset($seen[$key])) {
                continue;
            }
            $seen[$key] = true;
            $clean[] = $name;
        }

        return $clean === [] ? null : $clean;
    }

    /**
     * The owner's ID card. Sending a new one after a rejection puts the institution back in the
     * review queue. Once approved the card cannot be replaced from the app.
     */
    public function storeIdDocument(Institution $institution, UploadedFile $file): Institution
    {
        if (in_array($institution->status, [Institution::STATUS_APPROVED, Institution::STATUS_SUSPENDED], true)) {
            throw new InstitutionException('تمت مراجعة المؤسسة. لتغيير بطاقة الهوية تواصل مع الإدارة.');
        }
        if (! $file->isValid() || $file->getSize() <= 0) {
            throw new InstitutionException('تعذر استلام الملف، أعد المحاولة.');
        }

        $disk = Storage::disk('public');
        $path = $disk->putFile(self::ID_DOCUMENT_DIR . '/' . $institution->id, $file);
        if (! $path) {
            throw new InstitutionException('تعذر حفظ الملف، أعد المحاولة.', 500);
        }

        $old = $institution->id_document_path;
        $institution->update([
            'id_document_path' => $path,
            'status' => Institution::STATUS_PENDING,
            'review_note' => null,
        ]);
        if ($old && $old !== $path) {
            $disk->delete($old);
        }

        return $institution->refresh();
    }

    /** Short-lived signed link for the owner and the reviewers. */
    public function idDocumentUrl(Institution $institution, int $minutes = 30): ?string
    {
        if (! $institution->id_document_path) {
            return null;
        }

        return URL::temporarySignedRoute(
            'api.v1.media.institution_documents.view',
            Carbon::now()->addMinutes($minutes),
            ['institutionId' => $institution->id]
        );
    }

    /** What anyone may see about an approved institution. */
    public function publicSummary(Institution $institution): array
    {
        return [
            'id' => $institution->id,
            'slug' => $institution->slug,
            'type' => $institution->type,
            'type_label' => self::TYPE_LABELS[$institution->type] ?? $institution->type,
            'track' => $institution->track(),
            'name' => $institution->name,
            'description' => $institution->description,
            'wilaya' => $institution->wilaya,
            'city' => $institution->city,
            'logo_url' => $institution->logo_path ? Storage::disk('public')->url($institution->logo_path) : null,
            'cover_url' => $institution->cover_path ? Storage::disk('public')->url($institution->cover_path) : null,
            'headline' => $institution->headline,
            'specialties' => array_values($institution->specialties ?? []),
            'years_of_experience' => $institution->years_of_experience,
            'address' => $institution->address,
            'website_url' => $institution->website_url,
            'facebook_url' => $institution->facebook_url,
            'instagram_url' => $institution->instagram_url,
            'youtube_url' => $institution->youtube_url,
            'telegram_url' => $institution->telegram_url,
        ];
    }

    /** The owner's view: status, review note, ID card and counters. */
    public function ownerSummary(Institution $institution): array
    {
        return $this->publicSummary($institution) + [
            'status' => $institution->status,
            'status_label' => self::STATUS_LABELS[$institution->status] ?? $institution->status,
            'review_note' => $institution->review_note,
            'reviewed_at' => $institution->reviewed_at?->toIso8601String(),
            'phone' => $institution->phone,
            'has_id_document' => (bool) $institution->id_document_path,
            'id_document_url' => $this->idDocumentUrl($institution),
            'stats' => $this->stats($institution),
        ];
    }

    /** Short block for the signed-in user (auth/me). */
    public function brief(?Institution $institution): ?array
    {
        if ($institution === null) {
            return null;
        }

        return [
            'id' => $institution->id,
            'name' => $institution->name,
            'type' => $institution->type,
            'track' => $institution->track(),
            'status' => $institution->status,
            'has_id_document' => (bool) $institution->id_document_path,
        ];
    }

    public function stats(Institution $institution): array
    {
        $cohorts = StudyCohort::where('institution_id', $institution->id);
        $earnings = TeacherEarning::where('institution_id', $institution->id);

        return [
            'teachers' => InstitutionMember::where('institution_id', $institution->id)->active()->count(),
            'pending_invitations' => InstitutionMember::where('institution_id', $institution->id)
                ->where('status', InstitutionMember::STATUS_INVITED)->count(),
            'cohorts' => (clone $cohorts)->count(),
            'active_cohorts' => (clone $cohorts)->where('is_active', true)->count(),
            'students' => (int) (clone $cohorts)->sum('enrolled_count'),
            'net_earned' => round((float) (clone $earnings)->sum('net_amount'), 2),
            'available_balance' => round((float) TeacherEarning::where('teacher_id', $institution->owner_id)
                ->where('status', TeacherEarning::STATUS_AVAILABLE)->sum('net_amount'), 2),
        ];
    }

    /** Reviewers to tell when an institution sends its ID card. */
    public function notifyReviewers(Institution $institution): void
    {
        User::where('role', Role::ADMIN)->pluck('id')->each(fn (int $id) => AppNotification::create([
            'user_id' => $id,
            'type' => 'institution_review_requested',
            'title' => 'مؤسسة بانتظار المراجعة',
            'body' => "أرسلت «{$institution->name}» بطاقة هوية مالكها. راجعها من مركز التحكم ← المدارس والأكاديميات.",
            'data' => ['institution_id' => $institution->id],
        ]));
    }

    /** Labels for the apps. */
    public static function catalog(): array
    {
        return TeachingTracks::catalog() + [
            'institution_types' => array_map(
                fn ($k, $v) => ['value' => $k, 'label' => $v],
                array_keys(self::TYPE_LABELS),
                self::TYPE_LABELS
            ),
        ];
    }
}
