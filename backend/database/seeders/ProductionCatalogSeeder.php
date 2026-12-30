<?php

namespace Database\Seeders;

use Database\Seeders\Concerns\SeedsExerciseCatalog;
use Illuminate\Database\Seeder;

/**
 * Catálogo mínimo obrigatório pós-migration (produção / homologação).
 *
 * Exclui: usuários, empresas demo, pagamentos, treinos de teste, conteúdo QA.
 * Execução explícita: php artisan app:catalog:seed --force
 */
class ProductionCatalogSeeder extends Seeder
{
    use SeedsExerciseCatalog;

    public function setDryRun(bool $dryRun): void
    {
        $this->dryRun = $dryRun;
    }

    /** @var list<class-string<Seeder>> */
    public const SEEDERS = [
        RolesAndPermissionsSeeder::class,
        PlanSeeder::class,
        AiGovernanceSeeder::class,
        AppFeatureSeeder::class,
        AiFeatureCostSeeder::class,
        WorkoutImportFeatureSeeder::class,
        MuscleSeeder::class,
        ExerciseCatalogSeeder::class,
        NutrientSeeder::class,
        EspecialidadeSeeder::class,
        ActiveRestRoutineSeeder::class,
        MenuSeeder::class,
        AdminPortalMenusSeeder::class,
        ConfigurationCenterSeeder::class,
    ];

    public function run(): void
    {
        if ($this->dryRun) {
            $stats = $this->seedExerciseCatalogEntries();
            $this->command?->line('[dry-run] ExerciseCatalog: '.json_encode($stats));

            foreach (self::SEEDERS as $seederClass) {
                if ($seederClass === ExerciseCatalogSeeder::class) {
                    continue;
                }
                $this->command?->line("[dry-run] Would run: {$seederClass}");
            }

            return;
        }

        foreach (self::SEEDERS as $seederClass) {
            $this->call($seederClass);
        }
    }
}