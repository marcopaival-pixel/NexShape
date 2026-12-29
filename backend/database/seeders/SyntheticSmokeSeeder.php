<?php

namespace Database\Seeders;

use App\Models\User;
use Illuminate\Database\Seeder;

/**
 * Seed mínimo para validação de migrations no MySQL (CI), sem dependências do DatabaseSeeder completo.
 */
class SyntheticSmokeSeeder extends Seeder
{
    public function run(): void
    {
        if (User::query()->exists()) {
            return;
        }

        User::factory()->create([
            'name' => 'MySQL Smoke',
            'email' => 'mysql-smoke@nexshape.test',
        ]);
    }
}