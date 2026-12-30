<?php

namespace Database\Seeders;

use App\Models\DeployRelease;
use App\Support\AppVersion;
use Illuminate\Database\Seeder;

/**
 * Cria registro inicial de homologação pendente para a versão atual (não aprova deploy).
 */
class DeployHomologBootstrapSeeder extends Seeder
{
    public function run(): void
    {
        $version = AppVersion::current();

        $anyForVersion = DeployRelease::query()
            ->where('version', $version)
            ->where('environment', DeployRelease::ENV_HOMOLOG)
            ->exists();

        if ($anyForVersion) {
            return;
        }

        DeployRelease::create([
            'version' => $version,
            'environment' => DeployRelease::ENV_HOMOLOG,
            'status' => DeployRelease::STATUS_PENDING,
            'homolog_status' => DeployRelease::HOMOLOG_PENDING,
            'impact_level' => 'medium',
            'risk_level' => 'low',
            'git_branch' => null,
            'notes' => 'Registro inicial pendente — aprovar manualmente após evidências de teste (C1–C15).',
            'deployed_at' => null,
            'finished_at' => null,
            'is_current' => false,
        ]);
    }
}