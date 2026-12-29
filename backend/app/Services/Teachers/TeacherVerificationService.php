<?php

namespace App\Services\Teachers;

use App\Models\AppNotification;
use App\Models\Role;
use App\Models\TeacherVerification;
use App\Models\User;
use App\Services\Admin\AdminActionException;
use App\Services\CacheManagerService;
use App\Support\SupportCasePresenter;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Facades\URL;

/**
 * The verification tasks in the teacher's account. Two are essential: the phone number and an
 * identity document. As soon as both are there the file goes to the administration by itself.
 * Nothing here blocks the teacher: they teach first and complete this whenever they like.
 */
class TeacherVerificationService
{
    /** Inside the folder the web server already refuses to serve; opened only by signed links. */
    public const FOLDER = 'institution_ids/teachers';

    public const SLOT_ID = 'id';

    public const SLOT_PROOF = 'proof';

    private const COLUMNS = [
        self::SLOT_ID => ['type' => 'id_document_type', 'path' => 'id_document_path'],
        self::SLOT_PROOF => ['type' => 'proof_type', 'path' => 'proof_path'],
    ];

    /** Everything the app shows: the state, the tasks and the choices. */
    public function state(User $teacher): array
    {
        $file = $this->fileOf($teacher);
        $platform = $teacher->teacherPlatform;
        $hasPicture = filled($platform?->settings['avatar_url'] ?? null);

        return [
            'status' => $teacher->verification_status ?? 'unverified',
            'rejection_reason' => $teacher->verification_status === 'rejected' ? $teacher->rejection_reason : null,
            'phone' => $teacher->phone,
            'kind' => $file->kind,
            'kind_details' => $file->kind_details,
            'kind_label' => $file->kindLabel(),
            'id_document_type' => $file->id_document_type,
            'proof_type' => $file->proof_type,
            'can_change_id' => ! $teacher->is_verified,
            'tasks' => [
                $this->task('phone', 'رقم هاتفك', 'لتتواصل معك الإدارة. لا يظهر للتلاميذ.', filled($teacher->phone), true),
                $this->task('id_document', 'صورة بطاقة هويتك', 'بطاقة التعريف أو جواز السفر أو رخصة السياقة. تراها الإدارة فقط.', filled($file->id_document_path), true),
                $this->task('kind', 'عرّفنا بنفسك', 'أستاذ مرسّم، دروس خصوصية، طالب جامعي، صاحب خبرة... كل الحالات مقبولة.', filled($file->kind)),
                $this->task('proof', 'شهادة أو وثيقة', 'إن كانت عندك فقط. ليست شرطاً للتوثيق.', filled($file->proof_path)),
                $this->task('profile', 'صورتك ونبذة عنك', 'يراها التلاميذ في صفحتك.', $hasPicture && filled($platform?->bio)),
                $this->task('cohort', 'أول فوج لك', 'ليجدك التلاميذ وينضموا إليك.', $teacher->cohorts()->exists()),
            ],
            'options' => [
                'kinds' => SupportCasePresenter::options(TeacherVerification::KINDS),
                'id_types' => SupportCasePresenter::options(TeacherVerification::ID_TYPES),
                'proof_types' => SupportCasePresenter::options(TeacherVerification::PROOF_TYPES),
            ],
        ];
    }

    /** @param array{phone?: string, kind?: ?string, kind_details?: ?string} $data */
    public function saveDetails(User $teacher, array $data): User
    {
        return $this->change($teacher, function (User $teacher, TeacherVerification $file) use ($data) {
            if (array_key_exists('phone', $data)) {
                $teacher->update(['phone' => $data['phone']]);
            }
            if (array_key_exists('kind', $data)) {
                $file->fill(['kind' => $data['kind'], 'kind_details' => $data['kind_details'] ?? null])->save();
            }
        });
    }

    public function storeDocument(User $teacher, string $slot, string $type, UploadedFile $upload): User
    {
        $path = $upload->isValid() ? Storage::disk('public')->putFile(self::FOLDER . '/' . $teacher->id, $upload) : false;
        if (! $path) {
            throw new AdminActionException('تعذر حفظ الصورة. أعد إرسالها.', 500);
        }
        $columns = self::COLUMNS[$slot];

        try {
            return $this->change($teacher, function (User $teacher, TeacherVerification $file) use ($slot, $type, $path, $columns) {
                $this->mustBeReplaceable($teacher, $slot);
                $old = $file->{$columns['path']};
                $file->fill([$columns['type'] => $type, $columns['path'] => $path])->save();
                $this->deleteFile($old);
            });
        } catch (\Throwable $e) {
            Storage::disk('public')->delete($path);
            throw $e;
        }
    }

    /** Only the optional document can be taken back. */
    public function removeProof(User $teacher): User
    {
        return $this->change($teacher, function (User $teacher, TeacherVerification $file) {
            $old = $file->proof_path;
            $file->fill(['proof_type' => null, 'proof_path' => null])->save();
            $this->deleteFile($old);
        });
    }

    public function documentPath(User $teacher, string $slot): ?string
    {
        return $this->fileOf($teacher)->{self::COLUMNS[$slot]['path']};
    }

    /** Short-lived signed link, for the reviewers. */
    public function documentUrl(User $teacher, string $slot, int $minutes = 30): ?string
    {
        return $this->documentPath($teacher, $slot) === null ? null : URL::temporarySignedRoute(
            'api.v1.media.teacher_documents.view',
            now()->addMinutes($minutes),
            ['teacherId' => $teacher->id, 'slot' => $slot],
        );
    }

    private function change(User $teacher, callable $work): User
    {
        return DB::transaction(function () use ($teacher, $work) {
            $teacher = User::whereKey($teacher->id)->lockForUpdate()->firstOrFail();
            $file = $this->fileOf($teacher);
            $work($teacher, $file);
            $this->submitWhenReady($teacher, $file);
            DB::afterCommit(fn () => app(CacheManagerService::class)->invalidateTeacher($teacher->id));

            return $teacher->unsetRelation('verificationFile');
        });
    }

    /** A verified teacher keeps the badge whatever they add later. */
    private function submitWhenReady(User $teacher, TeacherVerification $file): void
    {
        if ($teacher->is_verified || $teacher->verification_status === 'pending' || blank($teacher->phone) || blank($file->id_document_path)) {
            return;
        }
        $teacher->update(['verification_status' => 'pending', 'rejection_reason' => null]);
        $file->fill(['submitted_at' => now()])->save();

        User::whereIn('role', [Role::ADMIN, Role::STAFF])->get()
            ->filter(fn (User $user) => ! $user->isSuspended() && $user->hasAdminPermission('teachers.approve'))
            ->each(fn (User $user) => AppNotification::create([
                'user_id' => $user->id,
                'type' => 'teacher_review_requested',
                'title' => 'أستاذ بانتظار التوثيق',
                'body' => "أرسل {$teacher->name} بطاقة هويته ورقم هاتفه. راجعه من مركز التحكم ← الأساتذة.",
                'data' => ['teacher_id' => $teacher->id],
            ]));
    }

    private function mustBeReplaceable(User $teacher, string $slot): void
    {
        if ($slot === self::SLOT_ID && $teacher->is_verified) {
            throw new AdminActionException('حسابك موثّق. لتغيير بطاقة الهوية راسل الإدارة.');
        }
    }

    private function deleteFile(?string $path): void
    {
        if ($path) {
            DB::afterCommit(fn () => Storage::disk('public')->delete($path));
        }
    }

    private function fileOf(User $teacher): TeacherVerification
    {
        return $teacher->verificationFile ?? new TeacherVerification(['teacher_id' => $teacher->id]);
    }

    /** @return array{key: string, title: string, hint: string, done: bool, required: bool} */
    private function task(string $key, string $title, string $hint, bool $done, bool $required = false): array
    {
        return compact('key', 'title', 'hint', 'done', 'required');
    }
}
