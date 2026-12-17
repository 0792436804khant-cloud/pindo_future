<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Http\Requests\Profile\StoreProfileItemRequest;
use App\Http\Requests\Profile\StoreProfileStoryRequest;
use App\Http\Requests\Profile\UploadProfileImageRequest;
use App\Models\Role;
use App\Services\Profiles\ProfileException;
use App\Services\Profiles\ProfileOwner;
use App\Services\Profiles\ProfileShowcaseService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/**
 * The signed-in teacher's or institution's own showcase: photo, cover, stories and items.
 * ProfileOwner limits every read and write to the caller's own showcase.
 */
class ProfileShowcaseController extends Controller
{
    public function __construct(private readonly ProfileShowcaseService $showcase) {}

    private function owner(Request $request): ProfileOwner
    {
        if (! in_array($request->user()?->role, [Role::TEACHER, Role::INSTITUTION], true)) {
            throw new ProfileException('الواجهة العامة متاحة للأساتذة والمؤسسات فقط.', 403);
        }

        return ProfileOwner::forUser($request->user());
    }

    public function show(Request $request): JsonResponse
    {
        return response()->json(['status' => 'success', 'data' => $this->showcase->showcase($this->owner($request))]);
    }

    public function uploadImage(UploadProfileImageRequest $request): JsonResponse
    {
        $slot = $request->validated('slot');
        $url = $this->showcase->storeImage($this->owner($request), $slot, $request->file('image'));

        return response()->json([
            'status' => 'success',
            'message' => $slot === 'avatar' ? 'تم تحديث صورة الملف.' : 'تم تحديث صورة الغلاف.',
            'data' => ['slot' => $slot, 'url' => $url],
        ]);
    }

    public function removeImage(Request $request, string $slot): JsonResponse
    {
        abort_unless(in_array($slot, ['avatar', 'cover'], true), 404);
        $this->showcase->removeImage($this->owner($request), $slot);

        return response()->json(['status' => 'success', 'message' => 'تمت إزالة الصورة.']);
    }

    public function storeStory(StoreProfileStoryRequest $request): JsonResponse
    {
        $story = $this->showcase->addStory($this->owner($request), $request->validated(), $request->file('media'));

        return response()->json([
            'status' => 'success',
            'message' => 'نُشرت الستوري، وتبقى ظاهرة 24 ساعة.',
            'data' => $this->showcase->presentStory($story),
        ], 201);
    }

    public function destroyStory(Request $request, int $storyId): JsonResponse
    {
        $this->showcase->deleteStory($this->owner($request), $storyId);

        return response()->json(['status' => 'success', 'message' => 'حُذفت الستوري.']);
    }

    public function storeItem(StoreProfileItemRequest $request): JsonResponse
    {
        $data = $request->safe()->except(['kind', 'media', 'photos']);
        $item = $this->showcase->addItem(
            $this->owner($request),
            $request->validated('kind'),
            $data,
            $request->file('media'),
            array_values(array_filter((array) $request->file('photos', []))),
        );

        return response()->json([
            'status' => 'success',
            'message' => 'تمت الإضافة إلى واجهتك.',
            'data' => $this->showcase->presentItem($item),
        ], 201);
    }

    public function destroyItem(Request $request, int $itemId): JsonResponse
    {
        $this->showcase->deleteItem($this->owner($request), $itemId);

        return response()->json(['status' => 'success', 'message' => 'تم الحذف.']);
    }

    /** Stories bar of the home screen: active stories of teachers and institutions. */
    public function feed(Request $request): JsonResponse
    {
        return response()->json(['status' => 'success', 'data' => $this->showcase->feed($request->user())]);
    }

    /** Anyone watching a story (public, throttled). */
    public function recordView(int $storyId): JsonResponse
    {
        $views = $this->showcase->recordView($storyId);
        abort_if($views === null, 404);

        return response()->json(['status' => 'success', 'data' => ['views_count' => $views]]);
    }
}
