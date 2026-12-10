<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

/** Algerian commune (geoalgeria dataset, 69 wilayas). Teachers are mapped at its centre point. */
class Commune extends Model
{
    public $timestamps = false;

    public $incrementing = false;

    protected $guarded = [];

    protected $casts = ['latitude' => 'float', 'longitude' => 'float'];
}
