<?php

namespace App\Http\Requests\Profile;

use App\Models\Role;
use Illuminate\Foundation\Http\FormRequest;

/** Showcase edits are for teachers and institution owners (ProfileOwner narrows to their own). */
abstract class ProfileRequest extends FormRequest
{
    public function authorize(): bool
    {
        return in_array($this->user()?->role, [Role::TEACHER, Role::INSTITUTION], true);
    }
}
