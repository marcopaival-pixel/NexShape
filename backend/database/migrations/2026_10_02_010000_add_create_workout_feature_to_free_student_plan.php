<?php

use App\Models\Plan;
use App\Models\PlanFeature;
use Illuminate\Database\Migrations\Migration;

return new class extends Migration
{
    public function up(): void
    {
        $freePlan = Plan::query()
            ->where('type', 'student')
            ->where('name', 'Free')
            ->first();

        if (! $freePlan) {
            return;
        }

        PlanFeature::updateOrCreate(
            ['plan_id' => $freePlan->id, 'feature_key' => 'create_workout'],
            ['is_enabled' => true]
        );

        \Illuminate\Support\Facades\Cache::forget("plan_features_v2_{$freePlan->id}");
        \Illuminate\Support\Facades\Cache::forget("plan_limits_v2_{$freePlan->id}");
    }

    public function down(): void
    {
        $freePlan = Plan::query()
            ->where('type', 'student')
            ->where('name', 'Free')
            ->first();

        if (! $freePlan) {
            return;
        }

        PlanFeature::query()
            ->where('plan_id', $freePlan->id)
            ->where('feature_key', 'create_workout')
            ->delete();
    }
};
