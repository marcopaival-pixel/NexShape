<?php

namespace Database\Seeders;

use Illuminate\Database\Seeder;

/**
 * @deprecated Use TrainingDemoSeeder (staging/local) — mantido para compatibilidade de scripts.
 */
class TrainingSeeder extends Seeder
{
    public function run(): void
    {
        $this->call(TrainingDemoSeeder::class);
    }
}