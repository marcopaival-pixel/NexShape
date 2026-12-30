<?php

namespace Database\Seeders;

use Database\Seeders\Concerns\GuardsSeederEnvironment;
use Illuminate\Database\Seeder;
use Illuminate\Support\Facades\DB;

/**
 * Cenário QA de progressão de cargas — somente staging/local.
 */
class ProgressionModuleSeeder extends Seeder
{
    use GuardsSeederEnvironment;

    private const DEMO_PLAN_NAME = '[SYNTHETIC] Treino A (Foco Força)';

    public function run(): void
    {
        $this->abortIfProduction();
        $this->abortUnlessQaEnvironment();

        $this->call(ExerciseCatalogSeeder::class);

        $user = DB::table('users')->first();
        if (! $user) {
            return;
        }

        $existingPlan = DB::table('training_plans')
            ->where('user_id', $user->id)
            ->where('name', self::DEMO_PLAN_NAME)
            ->first();

        if ($existingPlan) {
            return;
        }

        $planId = DB::table('training_plans')->insertGetId([
            'user_id' => $user->id,
            'name' => self::DEMO_PLAN_NAME,
            'description' => 'Plano de exemplo para testes de progressão.',
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        $supino = DB::table('exercises_catalog')->where('catalog_code', 'supino_reto_barra')->first()
            ?? DB::table('exercises_catalog')->where('name', 'Supino Reto com Barra')->first();

        if (! $supino) {
            return;
        }

        $tpExId = DB::table('training_plan_exercises')->insertGetId([
            'training_plan_id' => $planId,
            'exercise_id' => $supino->id,
            'position' => 0,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        for ($i = 1; $i <= 3; $i++) {
            DB::table('exercise_sets')->insert([
                'training_plan_exercise_id' => $tpExId,
                'set_number' => $i,
                'reps_target' => 5,
                'weight_target' => 80,
                'created_at' => now(),
                'updated_at' => now(),
            ]);
        }
    }
}