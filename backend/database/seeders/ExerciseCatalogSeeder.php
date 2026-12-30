<?php

namespace Database\Seeders;

use Database\Seeders\Concerns\SeedsExerciseCatalog;
use Illuminate\Database\Seeder;

/**
 * Catálogo global de exercícios (idempotente, sem truncate).
 */
class ExerciseCatalogSeeder extends Seeder
{
    use SeedsExerciseCatalog;

    public function run(): void
    {
        $stats = $this->seedExerciseCatalogEntries();

        $this->command?->info(sprintf(
            'ExerciseCatalog: %d criados, %d atualizados, %d personalizados preservados.',
            $stats['created'],
            $stats['updated'],
            $stats['skipped_custom'],
        ));
    }
}