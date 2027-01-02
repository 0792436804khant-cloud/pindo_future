<?php

namespace App\Services\Profiles;

use App\Models\User;
use App\Services\CacheManagerService;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;

/** The student's account photo. Only the student's own dashboard returns it. */
class StudentPhotoService
{
    public function __construct(private readonly CacheManagerService $cache) {}

    public function store(User $student, UploadedFile $file): string
    {
        // The name cannot be guessed: the public disk serves the file to anyone who has its address.
        $name = 'photo-' . Str::random(32) . '.' . strtolower($file->guessExtension() ?: 'jpg');
        $path = $file->storeAs('profile_media/u' . $student->id, $name, 'public');
        if ($path === false) {
            throw new ProfileException('تعذر حفظ الصورة، أعد المحاولة.', 500);
        }
        $this->replace($student, $path);

        return (string) self::url($student);
    }

    public function remove(User $student): void
    {
        $this->replace($student, null);
    }

    public static function url(User $student): ?string
    {
        return $student->avatar_path ? Storage::disk('public')->url($student->avatar_path) : null;
    }

    private function replace(User $student, ?string $path): void
    {
        $old = $student->avatar_path;
        $student->forceFill(['avatar_path' => $path])->save();
        if ($old && $old !== $path) {
            Storage::disk('public')->delete($old);
        }
        $this->cache->invalidateStudent($student->id);
    }
}
