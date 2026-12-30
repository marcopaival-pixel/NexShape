<?php

namespace Database\Seeders;

use Illuminate\Database\Seeder;

/**
 * Seeders idempotentes recomendados para homologação/staging após migrations.
 * Não inclui dados de QA nem aprovação automática de deploy.
 */
class HomologCatalogSeeder extends Seeder
{
    public function run(): void
    {
        $this->call([
            AiGovernanceSeeder::class,
            RolesAndPermissionsSeeder::class,
            PlanSeeder::class,
            AppFeatureSeeder::class,
            AiFeatureCostSeeder::class,
            AcademyCompanySeeder::class,
            MasterUserSeeder::class,
            MuscleSeeder::class,
            ExerciseCatalogSeeder::class,
            NutrientSeeder::class,
            EspecialidadeSeeder::class,
            ActiveRestRoutineSeeder::class,
            MenuSeeder::class,
            AdminPortalMenusSeeder::class,
            DeployHomologBootstrapSeeder::class,
        ]);
    }
}