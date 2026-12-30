<?php

namespace App\Console\Commands;

use Database\Seeders\ProductionCatalogSeeder;
use Illuminate\Console\Command;

class CatalogSeedCommand extends Command
{
    protected $signature = 'app:catalog:seed
        {--class=Database\\Seeders\\ProductionCatalogSeeder : Seeder de catálogo}
        {--dry-run : Simula sem gravar (relatório apenas)}
        {--force : Execução em produção}';

    protected $description = 'Seed idempotente de catálogos estruturais (não roda automaticamente no deploy).';

    public function handle(): int
    {
        $class = (string) $this->option('class');
        $dryRun = (bool) $this->option('dry-run');

        if (! class_exists($class)) {
            $this->error("Seeder não encontrado: {$class}");

            return self::FAILURE;
        }

        if (config('app.env') === 'production' && ! $this->option('force')) {
            $this->error('Em produção use --force após revisar o runbook (docs/RUNBOOK_PRODUCAO_NEXSHAPE.md).');

            return self::FAILURE;
        }

        $this->info('Catálogo: '.$class.($dryRun ? ' [dry-run]' : ''));

        /** @var ProductionCatalogSeeder $seeder */
        $seeder = $this->laravel->make($class);
        if (method_exists($seeder, 'setDryRun')) {
            $seeder->setDryRun($dryRun);
        } elseif (property_exists($seeder, 'dryRun')) {
            $seeder->dryRun = $dryRun;
        }

        $seeder->setCommand($this);
        $seeder->run();

        $this->info($dryRun ? 'Dry-run concluído.' : 'Catálogo aplicado.');

        return self::SUCCESS;
    }
}