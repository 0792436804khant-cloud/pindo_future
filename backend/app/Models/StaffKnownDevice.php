<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class StaffKnownDevice extends Model
{
    public $timestamps = false;

    protected $fillable = ['user_id', 'fingerprint', 'ip', 'user_agent', 'first_seen_at', 'last_seen_at'];

    protected $casts = ['first_seen_at' => 'datetime', 'last_seen_at' => 'datetime'];
}
