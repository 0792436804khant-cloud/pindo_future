<?php

namespace App\Services;

use App\Models\AppNotification;
use App\Models\ParentStudent;
use App\Models\User;
use Illuminate\Support\Facades\DB;

/**
 * Links a guardian to a student. The only proof accepted is the student's secret guardian code;
 * the student is told about every new guardian and can remove one, which also changes the code.
 */
class GuardianLinkService
{
    public const DEFAULT_RELATIONSHIP = 'Legal Guardian';

    public const INVALID_CODE_MESSAGE = 'رمز ربط الولي غير صحيح. اطلب من ابنك الرمز الظاهر في «حسابي» داخل تطبيقه، فقد تغيّر الرمز القديم.';

    public function studentByCode(?string $code): ?User
    {
        $code = mb_strtoupper(preg_replace('/\s+/u', '', (string) $code));

        return $code === '' ? null : User::where('role', 'student')->where('guardian_link_code', $code)->first();
    }

    /** @return array{link: ParentStudent, new: bool} */
    public function link(User $guardian, User $student, ?string $relationship = null): array
    {
        return DB::transaction(function () use ($guardian, $student, $relationship) {
            $link = ParentStudent::firstOrNew(['parent_id' => $guardian->id, 'student_id' => $student->id]);
            if ($link->exists && $link->status === 'active') {
                return ['link' => $link, 'new' => false];
            }

            $link->fill([
                'relationship' => $relationship ?: self::DEFAULT_RELATIONSHIP,
                'status' => 'active',
                'linked_at' => now(),
            ])->save();

            AppNotification::create([
                'user_id' => $student->id,
                'type' => 'guardian_linked',
                'title' => 'ارتبط ولي بحسابك',
                'body' => "أصبح {$guardian->name} يتابع دراستك كولي. إن كنت لا تعرفه، احذفه من «حسابي» ثم «أوليائي».",
                'data' => ['guardian_id' => $guardian->id],
            ]);

            return ['link' => $link, 'new' => true];
        });
    }

    /** The student removes a guardian. The code changes too, so the removed person cannot come back. */
    public function removeByStudent(User $student, int $guardianId): bool
    {
        return DB::transaction(function () use ($student, $guardianId) {
            $removed = ParentStudent::where('student_id', $student->id)
                ->where('parent_id', $guardianId)
                ->where('status', 'active')
                ->update(['status' => 'revoked']);
            if (! $removed) {
                return false;
            }

            $student->forceFill(['guardian_link_code' => User::newGuardianCode()])->save();
            AppNotification::create([
                'user_id' => $guardianId,
                'type' => 'guardian_removed',
                'title' => 'أُلغي ربطك بحساب تلميذ',
                'body' => "ألغى التلميذ {$student->name} ربط حسابه بحسابك. لإعادة الربط اطلب منه رمزه الجديد.",
                'data' => ['student_id' => $student->id],
            ]);

            return true;
        });
    }
}
