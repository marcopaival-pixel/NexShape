<?php

namespace Tests\Feature;

use App\Models\AiAgentRegistry;
use App\Models\AiCreditPackage;
use App\Models\ExerciseCatalog;
use App\Models\Plan;
use App\Models\User;
use Database\Seeders\HomologCatalogSeeder;
use Database\Seeders\TrainingDemoSeeder;
use Database\Seeders\ProductionCatalogSeeder;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use PHPUnit\Framework\Attributes\Group;
use Tests\TestCase;

#[Group('mysql')]
class MysqlHomologDatabaseSeederTest extends TestCase
{
    /** @var list<string> */
    private const FORBIDDEN_DATABASES = ['projetoacademia', 'nexshape_staging'];

    protected function setUp(): void
    {
        parent::setUp();

        if (getenv('NEXSHAPE_REQUIRE_MYSQL_TESTS') === '1' && config('database.default') !== 'mysql') {
            $this->fail('NEXSHAPE_REQUIRE_MYSQL_TESTS=1 exige DB_CONNECTION=mysql.');
        }
    }

    public function test_homolog_catalog_seeder_on_mysql_84(): void
    {
        $this->assertSafeDisposableDatabase();
        $this->artisanExitOk('migrate:fresh', ['--force' => true]);

        $this->seed(HomologCatalogSeeder::class);

        $this->assertSame(27, AiAgentRegistry::query()->count());
        $this->assertSame(
            'evolution-report-orchestrator:v2',
            AiAgentRegistry::query()->where('agent_key', 'evolution_report_comparison')->value('prompt_version')
        );

        $this->assertSame(8, Plan::query()->count());
        $this->assertSame(3, AiCreditPackage::query()->count());
        $this->assertGreaterThan(0, DB::table('muscles')->count());
        $this->assertGreaterThan(0, ExerciseCatalog::query()->where('is_system_catalog', true)->count());
        $this->assertGreaterThan(
            0,
            DB::table('exercise_muscles')->count(),
            'Vínculos exercício-músculo ausentes após ExerciseCatalogSeeder.'
        );

        $this->assertSame(1, User::query()->count(), 'HomologCatalogSeeder cria apenas o usuário master.');

        foreach (['mp_payments', 'financial_logs', 'subscriptions'] as $table) {
            if (Schema::hasTable($table)) {
                $this->assertSame(0, DB::table($table)->count());
            }
        }

        $this->assertCount(14, ProductionCatalogSeeder::SEEDERS);
    }

    public function test_database_seeder_on_disposable_mysql(): void
    {
        $this->assertSafeDisposableDatabase();
        $this->artisanExitOk('migrate:fresh', ['--force' => true]);

        $this->artisanExitOk('db:seed', ['--force' => true]);

        $this->assertGreaterThanOrEqual(1, User::query()->count());
        $this->assertSame(27, AiAgentRegistry::query()->count());
        $this->assertGreaterThan(
            0,
            DB::table('training_modules')->where('slug', 'like', TrainingDemoSeeder::DEMO_SLUG_PREFIX.'%')->count(),
            'TrainingDemoSeeder esperado em APP_ENV=testing.'
        );
    }

    private function assertSafeDisposableDatabase(): void
    {
        if (config('database.default') !== 'mysql') {
            $this->markTestSkipped('Requer DB_CONNECTION=mysql.');
        }

        if (config('app.env') !== 'testing') {
            $this->fail('Bloqueado: APP_ENV deve ser testing.');
        }

        $database = (string) DB::selectOne('SELECT DATABASE() AS db')->db;
        foreach (self::FORBIDDEN_DATABASES as $forbidden) {
            if (strcasecmp($database, $forbidden) === 0) {
                $this->fail('Banco protegido: '.$database);
            }
        }

        if (preg_match('/(?:^|_)(ci|audit|test|testing)(?:$|_)/i', $database) !== 1) {
            $this->fail('Banco não descartável: '.$database);
        }
    }

    private function artisanExitOk(string $command, array $parameters = []): void
    {
        $code = Artisan::call($command, $parameters);
        $this->assertSame(0, $code, "Artisan {$command} falhou: ".Artisan::output());
    }
}