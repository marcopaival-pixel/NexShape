<?php

namespace Tests\Feature;

use App\Models\AiAgentRegistry;
use App\Models\Plan;
use App\Models\Role;
use App\Models\User;
use Database\Seeders\AiGovernanceSeeder;
use Database\Seeders\PlanSeeder;
use Database\Seeders\ProductionCatalogSeeder;
use Database\Seeders\RolesAndPermissionsSeeder;
use Illuminate\Database\QueryException;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use PHPUnit\Framework\Attributes\Group;
use Tests\TestCase;

/**
 * Recuperação do cenário VPS: migrations completas, catalog seed parcial (AiGovernance
 * falha em prompt_version VARCHAR(30)), depois migration expand + app:catalog:seed.
 */
#[Group('mysql')]
class MysqlCatalogSeedRecoveryTest extends TestCase
{
    private const EXPAND_MIGRATION = '2026_12_30_140000_expand_ai_prompt_and_schema_version_columns';

    /** Agentes persistidos antes da falha com evolution-report-orchestrator:v2 (32 chars). */
    private const AGENT_KEYS_BEFORE_FAILURE = [
        'intent_classifier',
        'support',
        'training',
        'nutrition',
        'clinical',
        'analytics',
        'finance',
        'sales',
        'retention',
        'vision',
        'body_photo_validator',
        'workout_validator',
        'workout_extractor',
        'workout_consolidator',
        'workout_auditor',
        'nutrition_meal_text_parser',
        'workout_photo_parser',
        'fitness_training_generator',
        'fitness_meal_generator',
        'fitness_evolution_report',
        'smart_stack_suggestion',
        'advanced_contextual_agent',
        'nexbot_chat',
    ];

    private const LONG_PROMPT_VERSION = 'evolution-report-orchestrator:v2';

    /** @var list<string> */
    private const FORBIDDEN_DATABASES = [
        'projetoacademia',
        'nexshape_staging',
    ];

    /** @var list<array{table: string, column: string}> */
    private const VERSION_COLUMNS = [
        ['table' => 'ai_agent_registry', 'column' => 'prompt_version'],
        ['table' => 'ai_agent_registry', 'column' => 'schema_version'],
        ['table' => 'ai_execution_logs', 'column' => 'prompt_version'],
        ['table' => 'ai_execution_logs', 'column' => 'schema_version'],
        ['table' => 'evolution_reports', 'column' => 'prompt_version'],
        ['table' => 'evolution_reports', 'column' => 'schema_version'],
    ];

    protected function setUp(): void
    {
        parent::setUp();

        if (getenv('NEXSHAPE_REQUIRE_MYSQL_TESTS') === '1' && config('database.default') !== 'mysql') {
            $this->fail('NEXSHAPE_REQUIRE_MYSQL_TESTS=1 exige DB_CONNECTION=mysql (job mysql-migrations).');
        }
    }

    public function test_vps_partial_catalog_seed_recovers_after_version_column_expand(): void
    {
        $this->assertSafeDisposableDatabase();
        $this->artisanExitOk('migrate:fresh', ['--force' => true]);

        $this->simulateLegacyVarchar30VersionColumns();
        $this->unregisterExpandMigration();

        $this->seedStructuralCatalogBeforeAiGovernanceFailure();
        $this->assertSame(23, DB::table('ai_agent_registry')->count());

        $agentIdsByKey = AiAgentRegistry::query()
            ->whereIn('agent_key', self::AGENT_KEYS_BEFORE_FAILURE)
            ->pluck('id', 'agent_key')
            ->all();
        $this->assertCount(23, $agentIdsByKey);

        $rolesCount = Role::query()->count();
        $permissionsCount = DB::table('permissions')->count();
        $plansCount = Plan::query()->count();
        $this->assertSame(14, $rolesCount);
        $this->assertSame(20, $permissionsCount);
        $this->assertSame(8, $plansCount);

        $plan = Plan::query()->where('code', 'student_premium')->firstOrFail();
        $plan->price = 77.77;
        $plan->save();

        $this->assertNull(
            AiAgentRegistry::query()->where('agent_key', 'evolution_report_comparison')->first()
        );

        $this->artisanExitOk('migrate', ['--force' => true]);
        $this->assertVersionColumnsAreVarchar128();

        $this->artisanExitOk('app:catalog:seed', ['--force' => true]);

        $comparison = AiAgentRegistry::query()->where('agent_key', 'evolution_report_comparison')->first();
        $this->assertNotNull($comparison);
        $this->assertSame(self::LONG_PROMPT_VERSION, $comparison->prompt_version);
        $this->assertSame(strlen(self::LONG_PROMPT_VERSION), strlen((string) $comparison->prompt_version));

        $audit = AiAgentRegistry::query()->where('agent_key', 'evolution_report_audit')->first();
        $this->assertNotNull($audit);
        $this->assertSame(self::LONG_PROMPT_VERSION, $audit->prompt_version);

        $this->assertSame(27, AiAgentRegistry::query()->count());

        foreach (self::AGENT_KEYS_BEFORE_FAILURE as $key) {
            $current = AiAgentRegistry::query()->where('agent_key', $key)->first();
            $this->assertNotNull($current, "Agente {$key} ausente após recuperação.");
            $this->assertSame((int) $agentIdsByKey[$key], (int) $current->id, "ID do agente {$key} alterado.");
        }

        $this->assertSame($rolesCount, Role::query()->count());
        $this->assertSame($permissionsCount, DB::table('permissions')->count());
        $this->assertSame($plansCount, Plan::query()->count());
        $plan->refresh();
        $this->assertSame('77.77', (string) $plan->price);

        $this->assertSame(0, User::query()->count());
        $this->assertNoSyntheticFinancialRows();

        $this->assertCount(14, ProductionCatalogSeeder::SEEDERS);

        $agentsBeforeSecondRun = DB::table('ai_agent_registry')->count();
        $plansBeforeSecondRun = Plan::query()->count();
        $this->artisanExitOk('app:catalog:seed', ['--force' => true]);
        $this->assertSame($agentsBeforeSecondRun, DB::table('ai_agent_registry')->count());
        $this->assertSame($plansBeforeSecondRun, Plan::query()->count());
        $this->assertSame(self::LONG_PROMPT_VERSION, AiAgentRegistry::query()
            ->where('agent_key', 'evolution_report_comparison')
            ->value('prompt_version'));
    }

    public function test_expand_migration_is_idempotent_on_fresh_mysql(): void
    {
        $this->assertSafeDisposableDatabase();
        $this->artisanExitOk('migrate:fresh', ['--force' => true]);
        $this->assertVersionColumnsAreVarchar128();
        $this->artisanExitOk('migrate', ['--force' => true]);
        $this->assertVersionColumnsAreVarchar128();
    }

    private function seedStructuralCatalogBeforeAiGovernanceFailure(): void
    {
        $this->seed(RolesAndPermissionsSeeder::class);
        $this->seed(PlanSeeder::class);

        try {
            $this->seed(AiGovernanceSeeder::class);
            $this->fail('AiGovernanceSeeder deveria falhar com prompt_version VARCHAR(30).');
        } catch (QueryException $e) {
            $this->assertMatchesRegularExpression('/Data too long|1406/i', $e->getMessage());
        }
    }

    private function assertSafeDisposableDatabase(): void
    {
        if (config('database.default') !== 'mysql') {
            $this->markTestSkipped('Requer DB_CONNECTION=mysql (job CI mysql-migrations).');
        }

        if (config('app.env') !== 'testing') {
            $this->fail('migrate:fresh bloqueado: APP_ENV deve ser "testing", encontrado: '.config('app.env'));
        }

        $database = (string) DB::selectOne('SELECT DATABASE() AS db')->db;

        foreach (self::FORBIDDEN_DATABASES as $forbidden) {
            if (strcasecmp($database, $forbidden) === 0) {
                $this->fail('Operação destrutiva bloqueada no banco protegido: '.$database);
            }
        }

        $allowed = preg_match('/(?:^|_)(ci|audit|test|testing)(?:$|_)/i', $database) === 1;
        if (! $allowed) {
            $this->fail(
                'Banco '.$database.' não está na allowlist descartável (sufixos ci, audit, test, testing).'
            );
        }
    }

    private function artisanExitOk(string $command, array $parameters = []): void
    {
        $code = Artisan::call($command, $parameters);
        $this->assertSame(
            0,
            $code,
            "Artisan {$command} falhou (exit {$code}): ".Artisan::output()
        );
    }

    private function simulateLegacyVarchar30VersionColumns(): void
    {
        foreach (self::VERSION_COLUMNS as $target) {
            if (! Schema::hasTable($target['table']) || ! Schema::hasColumn($target['table'], $target['column'])) {
                continue;
            }

            $meta = DB::selectOne(
                'SELECT IS_NULLABLE, COLLATION_NAME FROM information_schema.COLUMNS
                 WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND COLUMN_NAME = ?',
                [$target['table'], $target['column']]
            );
            if ($meta === null) {
                continue;
            }

            $nullable = strtoupper((string) $meta->IS_NULLABLE) === 'YES' ? 'NULL' : 'NOT NULL';
            $default = $nullable === 'NULL' ? 'DEFAULT NULL' : '';
            $collation = $meta->COLLATION_NAME ? ' COLLATE '.(string) $meta->COLLATION_NAME : '';

            DB::statement(sprintf(
                'ALTER TABLE `%s` MODIFY `%s` VARCHAR(30) %s %s%s',
                $target['table'],
                $target['column'],
                $nullable,
                $default,
                $collation
            ));
        }
    }

    private function unregisterExpandMigration(): void
    {
        DB::table('migrations')->where('migration', self::EXPAND_MIGRATION)->delete();
    }

    private function assertVersionColumnsAreVarchar128(): void
    {
        foreach (self::VERSION_COLUMNS as $target) {
            if (! Schema::hasTable($target['table'])) {
                continue;
            }

            $meta = DB::selectOne(
                'SELECT COLUMN_TYPE, IS_NULLABLE, COLLATION_NAME FROM information_schema.COLUMNS
                 WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND COLUMN_NAME = ?',
                [$target['table'], $target['column']]
            );
            $this->assertNotNull($meta, "{$target['table']}.{$target['column']} ausente.");
            $this->assertSame('varchar(128)', strtolower((string) $meta->COLUMN_TYPE));
            $this->assertSame('YES', strtoupper((string) $meta->IS_NULLABLE));
            if ($meta->COLLATION_NAME !== null) {
                $this->assertSame('utf8mb4_unicode_ci', (string) $meta->COLLATION_NAME);
            }
        }
    }

    private function assertNoSyntheticFinancialRows(): void
    {
        foreach (['mp_payments', 'financial_logs', 'subscriptions', 'ai_credit_transactions'] as $table) {
            if (Schema::hasTable($table)) {
                $this->assertSame(0, DB::table($table)->count(), "Tabela {$table} deveria estar vazia no catálogo estrutural.");
            }
        }
    }
}