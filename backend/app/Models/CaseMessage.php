<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\URL;

/** One message between a user and the administration, in a support case or a report. */
class CaseMessage extends Model
{
    protected $fillable = ['support_case_id', 'content_report_id', 'sender_id', 'from_staff', 'body', 'image_path'];

    protected $casts = ['from_staff' => 'boolean'];

    public function supportCase(): BelongsTo
    {
        return $this->belongsTo(SupportCase::class);
    }

    public function contentReport(): BelongsTo
    {
        return $this->belongsTo(ContentReport::class);
    }

    public function sender(): BelongsTo
    {
        return $this->belongsTo(User::class, 'sender_id');
    }

    /** @return list<string> pictures in the user's own conversations, sent by either side */
    public static function imagesOf(User $user): array
    {
        return self::whereNotNull('image_path')
            ->where(fn ($q) => $q
                ->whereIn('support_case_id', SupportCase::where('user_id', $user->id)->select('id'))
                ->orWhereIn('content_report_id', ContentReport::where('reporter_id', $user->id)->select('id')))
            ->pluck('image_path')->all();
    }

    /** Pictures can show bank details: they are only opened through a short-lived signed link. */
    public function imageUrl(int $minutes = 30): ?string
    {
        if (blank($this->image_path)) {
            return null;
        }
        // The same link within a time slot, so that a refresh does not download the picture again.
        $slot = $minutes * 60;
        $expires = Carbon::createFromTimestamp((int) (ceil(time() / $slot) * $slot) + $slot);

        return URL::temporarySignedRoute('api.v1.media.case_images.view', $expires, ['messageId' => $this->id]);
    }
}
