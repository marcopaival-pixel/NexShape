<?php

namespace Database\Seeders\Concerns;

use App\Models\ExerciseCatalog;
use App\Models\Muscle;
use App\Support\Catalog\ExerciseCatalogDefinitions;
use App\Support\Catalog\ExerciseEquipmentValues;

trait SeedsExerciseCatalog
{
    protected bool $dryRun = false;

    /**
     * @return array{created: int, updated: int, skipped_custom: int, muscles_linked: int}
     */
    protected function seedExerciseCatalogEntries(): array
    {
        $this->ensureMusclesSeeded();

        $stats = ['created' => 0, 'updated' => 0, 'skipped_custom' => 0, 'muscles_linked' => 0];

        foreach (ExerciseCatalogDefinitions::entries() as $definition) {
            $result = $this->upsertCatalogExercise($definition);
            if (isset($stats[$result])) {
                $stats[$result]++;
            }
        }

        return $stats;
    }

    /**
     * @param  array<string, mixed>  $definition
     */
    protected function upsertCatalogExercise(array $definition): string
    {
        $code = $definition['catalog_code'];
        $muscleNames = $definition['muscles'];
        unset($definition['muscles']);

        /** @var ExerciseCatalog|null $exercise */
        $exercise = ExerciseCatalog::query()->where('catalog_code', $code)->first();

        $byName = ExerciseCatalog::query()->where('name', $definition['name'])->first();
        if ($byName && $byName->catalog_code && $byName->catalog_code !== $code) {
            return 'skipped_custom';
        }

        if ($byName && ! $byName->is_system_catalog) {
            return 'skipped_custom';
        }

        if (! $exercise) {
            $exercise = $byName;
        }

        if ($this->dryRun) {
            return $exercise ? 'updated' : 'created';
        }

        $definition['equipment'] = ExerciseEquipmentValues::normalize($definition['equipment'] ?? null);

        if (! $exercise) {
            $exercise = new ExerciseCatalog();
            $exercise->catalog_code = $code;
            $exercise->is_system_catalog = true;
            $exercise->fill(array_merge($definition, ['is_active' => true]));
            $exercise->save();
            $this->syncExerciseMuscles($exercise, $muscleNames);

            return 'created';
        }

        if (! $exercise->is_system_catalog && $exercise->catalog_code !== $code) {
            return 'skipped_custom';
        }

        if ($exercise->catalog_code === null) {
            $exercise->catalog_code = $code;
            $exercise->is_system_catalog = true;
        }

        $meta = [
            'muscle_group' => $definition['muscle_group'],
            'equipment' => ExerciseEquipmentValues::normalize($definition['equipment'] ?? null),
            'difficulty' => $definition['difficulty'],
            'is_active' => true,
        ];

        if (! $exercise->instructions || $exercise->is_system_catalog) {
            $meta['instructions'] = $definition['instructions'];
        }

        $exercise->fill($meta);
        $exercise->save();
        $this->syncExerciseMuscles($exercise, $muscleNames);

        return 'updated';
    }

    /**
     * @param  list<string>  $muscleNames
     */
    private function syncExerciseMuscles(ExerciseCatalog $exercise, array $muscleNames): void
    {
        if ($this->dryRun) {
            return;
        }

        if (! $exercise->is_system_catalog) {
            return;
        }

        $ids = Muscle::query()->whereIn('name', $muscleNames)->pluck('id')->all();
        if ($ids !== []) {
            $exercise->muscles()->syncWithoutDetaching($ids);
        }
    }

    public function setDryRun(bool $dryRun): void
    {
        $this->dryRun = $dryRun;
    }

    protected function ensureMusclesSeeded(): void
    {
        if ($this->dryRun) {
            return;
        }

        if (Muscle::query()->exists()) {
            return;
        }

        $this->call(MuscleSeeder::class);
    }
}