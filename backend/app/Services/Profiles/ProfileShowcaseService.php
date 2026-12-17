<?php

namespace App\Services\Profiles;

use App\Models\CohortMember;
use App\Models\Institution;
use App\Models\ProfileItem;
use App\Models\ProfileStory;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\TeacherPlatform;
use App\Models\User;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;

/**
 * The public showcase of a teacher or an institution: profile photo and cover, 24-hour stories,
 * workplaces, students' results, cohort schedules and a gallery of photos and files.
 * Files live on the persistent public disk under profile_media/.
 */
class ProfileShowcaseService
{
    public const MAX_ACTIVE_STORIES = 30;
    public const MAX_ITEMS_PER_KIND = 60;

    /** Fields kept for each kind of item (anything else sent is dropped). */
    public const KIND_FIELDS = [
        ProfileItem::KIND_WORKPLACE => ['name', 'type', 'wilaya', 'role', 'period', 'is_current'],
        ProfileItem::KIND_STUDENT_RESULT => [
            'student_name', 'exam', 'stream', 'mark', 'general_average', 'grade_label',
            'appreciation', 'wilaya', 'school', 'testimonial',
        ],
        ProfileItem::KIND_COHORT_SCHEDULE => [
            'cohort_name', 'subject', 'level_and_stream', 'days_and_times', 'location',
            'enrolled_count', 'max_capacity', 'monthly_price', 'status',
        ],
        ProfileItem::KIND_GALLERY => ['caption'],
    ];

    /** Keys of each kind in the showcase payload (the apps already read these names). */
    public const KIND_KEYS = [
        ProfileItem::KIND_WORKPLACE => 'workplaces',
        ProfileItem::KIND_STUDENT_RESULT => 'student_results',
        ProfileItem::KIND_COHORT_SCHEDULE => 'cohort_schedules',
        ProfileItem::KIND_GALLERY => 'gallery',
    ];

    // ------------------------------------------------------------------ photo and cover

    /** Stores the profile photo (slot "avatar") or the cover (slot "cover") and returns its URL. */
    public function storeImage(ProfileOwner $owner, string $slot, UploadedFile $file): string
    {
        $path = $this->store($owner, $slot, $file);

        if ($owner->institution) {
            $column = $slot === 'avatar' ? 'logo_path' : 'cover_path';
            $old = $owner->institution->{$column};
            $owner->institution->update([$column => $path]);
            $this->deleteFile($old);
        } else {
            $platform = TeacherPlatform::firstOrNew(['user_id' => $owner->user->id]);
            $settings = is_array($platform->settings) ? $platform->settings : [];
            $this->deleteFile($settings[$slot . '_path'] ?? null);
            $settings[$slot . '_path'] = $path;
            $settings[$slot === 'avatar' ? 'avatar_url' : 'cover_image_url'] = $this->url($path);
            $platform->settings = $settings;
            $platform->save();
        }

        return $this->url($path);
    }

    public function removeImage(ProfileOwner $owner, string $slot): void
    {
        if ($owner->institution) {
            $column = $slot === 'avatar' ? 'logo_path' : 'cover_path';
            $this->deleteFile($owner->institution->{$column});
            $owner->institution->update([$column => null]);

            return;
        }

        $platform = TeacherPlatform::where('user_id', $owner->user->id)->first();
        if ($platform === null) {
            return;
        }
        $settings = is_array($platform->settings) ? $platform->settings : [];
        $this->deleteFile($settings[$slot . '_path'] ?? null);
        unset($settings[$slot . '_path'], $settings[$slot === 'avatar' ? 'avatar_url' : 'cover_image_url']);
        $platform->settings = $settings;
        $platform->save();
    }

    // ------------------------------------------------------------------ stories

    public function addStory(ProfileOwner $owner, array $data, ?UploadedFile $file): ProfileStory
    {
        // Expired stories are hidden at once; their files are cleaned here (hourly for everyone).
        if (Cache::add('profile_stories:pruned', 1, now()->addHour())) {
            $this->pruneExpired();
        } else {
            $this->pruneExpired($owner);
        }

        $active = $owner->scope(ProfileStory::query())->active()->count();
        if ($active >= self::MAX_ACTIVE_STORIES) {
            throw new ProfileException('وصلت إلى الحد الأقصى للستوري النشطة (' . self::MAX_ACTIVE_STORIES . '). احذف بعضها أولاً.');
        }

        $type = $data['media_type'] ?? ProfileStory::TYPE_TEXT;
        if ($type !== ProfileStory::TYPE_TEXT && $file === null) {
            throw new ProfileException('اختر الصورة أو الفيديو أو الملف الذي تريد نشره.');
        }
        if ($type === ProfileStory::TYPE_TEXT && trim((string) ($data['text'] ?? '')) === '') {
            throw new ProfileException('اكتب نص الستوري.');
        }

        $path = $file ? $this->store($owner, 'story', $file) : null;

        return ProfileStory::create($owner->attributes() + [
            'media_type' => $type,
            'text' => $data['text'] ?? null,
            'media_path' => $path,
            'media_mime' => $file?->getMimeType(),
            'file_name' => $file ? Str::limit($file->getClientOriginalName(), 250, '') : null,
            'file_size' => $file?->getSize(),
            'tag' => $data['tag'] ?? null,
            'link_url' => $data['link_url'] ?? null,
            'link_title' => $data['link_title'] ?? null,
            'is_live_alert' => (bool) ($data['is_live_alert'] ?? false),
            'expires_at' => now()->addHours(ProfileStory::LIFETIME_HOURS),
        ]);
    }

    public function deleteStory(ProfileOwner $owner, int $storyId): void
    {
        $story = $owner->scope(ProfileStory::query())->whereKey($storyId)->first();
        if ($story === null) {
            throw new ProfileException('لم نجد هذه الستوري.', 404);
        }
        $this->deleteFile($story->media_path);
        $story->delete();
    }

    /** A student watched a story. Returns the new count, or null when it expired. */
    public function recordView(int $storyId): ?int
    {
        $story = ProfileStory::active()->whereKey($storyId)->first();
        if ($story === null) {
            return null;
        }
        $story->increment('views_count');

        return $story->views_count;
    }

    /** Deletes expired stories and their files. Returns how many were removed. */
    public function pruneExpired(?ProfileOwner $owner = null): int
    {
        $query = ProfileStory::where('expires_at', '<=', now());
        if ($owner) {
            $owner->scope($query);
        }
        $removed = 0;
        $query->orderBy('id')->chunkById(200, function ($stories) use (&$removed) {
            foreach ($stories as $story) {
                $this->deleteFile($story->media_path);
                $story->delete();
                $removed++;
            }
        });

        return $removed;
    }

    // ------------------------------------------------------------------ items

    /** @param  UploadedFile[]  $photos  extra photos of the entry (student results only) */
    public function addItem(ProfileOwner $owner, string $kind, array $data, ?UploadedFile $file, array $photos = []): ProfileItem
    {
        if (! array_key_exists($kind, self::KIND_FIELDS)) {
            throw new ProfileException('نوع غير معروف.');
        }
        $count = $owner->scope(ProfileItem::query())->where('kind', $kind)->count();
        if ($count >= self::MAX_ITEMS_PER_KIND) {
            throw new ProfileException('وصلت إلى الحد الأقصى لهذا القسم (' . self::MAX_ITEMS_PER_KIND . ').');
        }
        if ($kind === ProfileItem::KIND_GALLERY && $file === null) {
            throw new ProfileException('اختر الصورة أو الملف.');
        }

        if ($photos !== [] && $kind !== ProfileItem::KIND_STUDENT_RESULT) {
            throw new ProfileException('الصور المتعددة متاحة لنتائج الطلاب فقط.');
        }
        if (count($photos) > ProfileItem::MAX_PHOTOS) {
            throw new ProfileException('يمكن إضافة ' . ProfileItem::MAX_PHOTOS . ' صور على الأكثر.');
        }

        $path = $file ? $this->store($owner, $kind, $file) : null;
        $photoPaths = array_map(fn (UploadedFile $photo) => $this->store($owner, $kind, $photo), $photos);

        return ProfileItem::create($owner->attributes() + [
            'kind' => $kind,
            'data' => array_intersect_key($data, array_flip(self::KIND_FIELDS[$kind])),
            'media_path' => $path,
            'file_name' => $file ? Str::limit($file->getClientOriginalName(), 250, '') : null,
            'photo_paths' => $photoPaths ?: null,
            'position' => $count,
        ]);
    }

    public function deleteItem(ProfileOwner $owner, int $itemId): void
    {
        $item = $owner->scope(ProfileItem::query())->whereKey($itemId)->first();
        if ($item === null) {
            throw new ProfileException('لم نجد هذا العنصر.', 404);
        }
        $this->deleteFile($item->media_path);
        foreach ($item->photo_paths ?? [] as $photo) {
            $this->deleteFile($photo);
        }
        $item->delete();
    }

    /**
     * Active stories grouped by who posted them (a teacher or an institution), for the students'
     * stories bar. The viewer's own teachers and schools come first, then the most recent.
     */
    public function feed(?User $viewer, int $limit = 25): array
    {
        $stories = ProfileStory::active()
            ->with(['user:id,name,role,teacher_id', 'user.teacherPlatform:id,user_id,settings', 'institution'])
            ->orderByDesc('id')
            ->limit(500)
            ->get();

        $mine = ['teachers' => [], 'institutions' => []];
        if ($viewer && $viewer->role === Role::STUDENT) {
            $cohortIds = CohortMember::where('student_id', $viewer->id)->pluck('cohort_id');
            $cohorts = StudyCohort::whereIn('id', $cohortIds)->get(['id', 'teacher_id', 'institution_id']);
            $mine['teachers'] = $cohorts->pluck('teacher_id')->filter()->unique()->all();
            $mine['institutions'] = $cohorts->pluck('institution_id')->filter()->unique()->all();
        }

        $groups = [];
        foreach ($stories as $story) {
            $institution = $story->institution;
            if ($story->institution_id) {
                if (! $institution || $institution->status !== Institution::STATUS_APPROVED) {
                    continue;
                }
                $key = 'i' . $institution->id;
                $groups[$key] ??= [
                    'owner_type' => 'institution',
                    'owner_id' => $institution->id,
                    'name' => $institution->name,
                    'avatar_url' => $institution->logo_path ? $this->url($institution->logo_path) : null,
                    'slug' => $institution->slug,
                    'teacher_id' => null,
                    'is_mine' => in_array($institution->id, $mine['institutions'], true),
                    'stories' => [],
                ];
            } else {
                $teacher = $story->user;
                if (! $teacher || $teacher->role !== Role::TEACHER) {
                    continue;
                }
                $key = 'u' . $teacher->id;
                $groups[$key] ??= [
                    'owner_type' => 'teacher',
                    'owner_id' => $teacher->id,
                    'name' => $teacher->name,
                    'avatar_url' => $teacher->teacherPlatform?->settings['avatar_url'] ?? null,
                    'slug' => null,
                    'teacher_id' => $teacher->teacher_id,
                    'is_mine' => in_array($teacher->id, $mine['teachers'], true),
                    'stories' => [],
                ];
            }
            $groups[$key]['stories'][] = $this->presentStory($story);
        }

        $groups = array_values($groups);
        foreach ($groups as &$group) {
            // Oldest first inside a group, like a story player.
            $group['stories'] = array_reverse($group['stories']);
            $group['has_live_alert'] = collect($group['stories'])->contains('is_live_alert', true);
        }
        unset($group);
        usort($groups, fn ($a, $b) => [$b['is_mine'], $b['has_live_alert']] <=> [$a['is_mine'], $a['has_live_alert']]);

        return array_slice($groups, 0, $limit);
    }

    // ------------------------------------------------------------------ presenters

    /**
     * Stories and items of a showcase, grouped under the names the apps read:
     * stories, workplaces, student_results, cohort_schedules, gallery.
     */
    public function showcase(ProfileOwner $owner): array
    {
        $stories = $owner->scope(ProfileStory::query())->active()->orderByDesc('id')->get()
            ->map(fn (ProfileStory $s) => $this->presentStory($s))->values()->all();

        $items = $owner->scope(ProfileItem::query())->orderBy('position')->orderBy('id')->get()->groupBy('kind');

        $result = ['stories' => $stories];
        foreach (self::KIND_KEYS as $kind => $key) {
            $result[$key] = ($items[$kind] ?? collect())->map(fn (ProfileItem $i) => $this->presentItem($i))->values()->all();
        }

        return $result;
    }

    public function presentStory(ProfileStory $story): array
    {
        $url = $story->media_path ? $this->url($story->media_path) : null;

        return [
            'id' => $story->id,
            'media_type' => $story->media_type,
            'text' => $story->text ?? '',
            'image_url' => $story->media_type === ProfileStory::TYPE_IMAGE ? $url : null,
            'video_url' => $story->media_type === ProfileStory::TYPE_VIDEO ? $url : null,
            'file_url' => $story->media_type === ProfileStory::TYPE_FILE ? $url : null,
            'file_name' => $story->file_name,
            'file_size_bytes' => $story->file_size,
            'tag' => $story->tag,
            'custom_link_url' => $story->link_url,
            'custom_link_title' => $story->link_title,
            'action_link' => $story->link_url,
            'action_button_text' => $story->link_title,
            'is_live_alert' => $story->is_live_alert,
            'views_count' => $story->views_count,
            'time_ago' => $story->created_at?->locale('ar')->diffForHumans(),
            'created_at' => $story->created_at?->toIso8601String(),
            'expires_at' => $story->expires_at?->toIso8601String(),
        ];
    }

    public function presentItem(ProfileItem $item): array
    {
        return ['id' => $item->id, 'kind' => $item->kind] + ($item->data ?? []) + [
            'media_url' => $item->media_path ? $this->url($item->media_path) : null,
            'file_name' => $item->file_name,
            'photos' => array_map(fn (string $path) => $this->url($path), $item->photo_paths ?? []),
        ];
    }

    // ------------------------------------------------------------------ files

    private function store(ProfileOwner $owner, string $prefix, UploadedFile $file): string
    {
        $extension = strtolower($file->guessExtension() ?: $file->getClientOriginalExtension() ?: 'bin');
        $path = $file->storeAs($owner->folder(), $prefix . '-' . Str::random(20) . '.' . $extension, 'public');
        if ($path === false) {
            throw new ProfileException('تعذر حفظ الملف، أعد المحاولة.', 500);
        }

        return $path;
    }

    private function url(string $path): string
    {
        return Storage::disk('public')->url($path);
    }

    private function deleteFile(?string $path): void
    {
        if ($path && str_starts_with($path, 'profile_media/')) {
            Storage::disk('public')->delete($path);
        }
    }
}
