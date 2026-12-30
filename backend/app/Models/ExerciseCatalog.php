<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use App\Traits\Configurable;

class ExerciseCatalog extends Model
{
    use Configurable;
    protected $table = 'exercises_catalog';

    protected $fillable = [
        'catalog_code',
        'name',
        'muscle_group',
        'equipment',
        'difficulty',
        'instructions',
        'video_url',
        'is_active',
        'is_system_catalog',
        'tips',
        'common_mistakes',
        'video_type',
    ];

    protected $casts = [
        'is_active' => 'boolean',
        'is_system_catalog' => 'boolean',
        'tips' => 'array',
        'common_mistakes' => 'array',
    ];

    public function muscles()
    {
        return $this->belongsToMany(Muscle::class, 'exercise_muscles', 'exercise_id', 'muscle_id');
    }
}
