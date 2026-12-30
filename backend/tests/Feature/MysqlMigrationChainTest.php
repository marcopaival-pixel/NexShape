<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Database\QueryException;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use PHPUnit\Framework\Attributes\Group;
use Tests\TestCase;

/**
 * Cadeia completa de migrations em MySQL 8.4 (CI). Excluído do testsuite Feature (phpunit.xml).
 */
#[Group('mysql')]
class MysqlMigrationChainTest extends TestCase
{
    private const DRAFTS_MIGRATION = '2026_07_28_175902_create_drafts_table';

    private const REPAIR_MIGRATION = '2026_12_29_120000_repair_drafts_table_if_partial';

    /** @var list<string> */
    private const FORBIDDEN_DATABASES = [
        'projetoacademia',
        'nexshape_staging',
    ];

    protected function setUp(): void
    {
        parent::setUp();

        if (getenv('NEXSHAPE_REQUIRE_MYSQL_TESTS') === '1' && config('database.default') !== 'mysql') {
            $this->fail('NEXSHAPE_REQUIRE_MYSQL_TESTS=1 exige DB_CONNECTION=mysql (job mysql-migrations).');
        }
    }

    private function requireMysqlOrSkip(): void
    {
        if (config('database.default') !== 'mysql') {
            $this->markTestSkipped('Requer DB_CONNECTION=mysql (job CI mysql-migrations / phpunit --testsuite=MySQL-Migrations).');
        }
    }

    private function assertSafeDisposableDatabase(): void
    {
        $this->requireMysqlOrSkip();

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
                'Banco '.$database.' não está na allowlist descartável (sufixos ci, audit, test, testing); defina DB_DATABASE=nexshape_ci ou equivalente.'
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

    public function test_fresh_migrations_complete_without_pending(): void
    {
        $this->assertSafeDisposableDatabase();
        $this->artisanExitOk('migrate:fresh', ['--force' => true]);
        $this->artisanExitOk('migrate', ['--force' => true]);

        $pending = collect(glob(database_path('migrations/*.php')))
            ->map(fn (string $path) => pathinfo($path, PATHINFO_FILENAME))
            ->diff(
                DB::table('migrations')->pluck('migration')
            );

        $this->assertTrue($pending->isEmpty(), 'Migrations pendentes: '.$pending->implode(', '));

        $tableCount = DB::selectOne(
            'SELECT COUNT(*) AS c FROM information_schema.TABLES WHERE TABLE_SCHEMA = DATABASE()'
        );
        $this->assertGreaterThan(50, (int) $tableCount->c);
    }

    public function test_migrate_is_idempotent_after_fresh(): void
    {
        $this->assertSafeDisposableDatabase();
        $this->artisanExitOk('migrate:fresh', ['--force' => true]);
        $this->artisanExitOk('migrate', ['--force' => true]);
        $this->artisanExitOk('migrate', ['--force' => true]);
    }

    public function test_drafts_user_id_matches_users_primary_key(): void
    {
        $this->requireMysqlOrSkip();

        if (! Schema::hasTable('drafts')) {
            $this->artisanExitOk('migrate', ['--force' => true]);
        }

        $drafts = DB::selectOne(
            'SELECT COLUMN_TYPE FROM information_schema.COLUMNS
             WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND COLUMN_NAME = ?',
            ['drafts', 'user_id']
        );
        $users = DB::selectOne(
            'SELECT COLUMN_TYPE FROM information_schema.COLUMNS
             WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND COLUMN_NAME = ?',
            ['users', 'id']
        );

        $this->assertNotNull($drafts);
        $this->assertNotNull($users);
        $this->assertSame($users->COLUMN_TYPE, $drafts->COLUMN_TYPE);

        $fk = DB::selectOne(
            'SELECT CONSTRAINT_NAME FROM information_schema.TABLE_CONSTRAINTS
             WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND CONSTRAINT_NAME = ?',
            ['drafts', 'drafts_user_id_foreign']
        );
        $this->assertNotNull($fk);
    }

    public function test_synthetic_seed_runs_on_empty_users(): void
    {
        $this->assertSafeDisposableDatabase();
        $this->artisanExitOk('migrate:fresh', ['--force' => true]);

        if (DB::table('users')->count() > 0) {
            $this->markTestSkipped('Seed sintético exige users vazio após fresh.');
        }

        $this->artisanExitOk('db:seed', [
            '--class' => 'Database\\Seeders\\SyntheticSmokeSeeder',
            '--force' => true,
        ]);

        $this->assertGreaterThan(0, DB::table('users')->count());
    }

    public function test_vps_partial_drafts_scenario_recovers_full_structure(): void
    {
        $this->assertSafeDisposableDatabase();
        $this->artisanExitOk('migrate:fresh', ['--force' => true]);

        $expected = $this->captureDraftsStructure();

        $this->simulateVpsPartialDraftsTable();
        $this->unregisterDraftsMigrations();

        $this->artisanExitOk('migrate', ['--force' => true]);

        $recovered = $this->captureDraftsStructure();
        $this->assertDraftsStructuresEquivalent($expected, $recovered);

        $this->assertDraftsConstraintDetails();
        $this->artisanExitOk('migrate', ['--force' => true]);
    }

    public function test_partial_drafts_with_valid_data_preserves_rows(): void
    {
        $this->assertSafeDisposableDatabase();
        $this->artisanExitOk('migrate:fresh', ['--force' => true]);

        $userId = User::factory()->create([
            'email' => 'draft-owner@nexshape.test',
        ])->id;

        DB::table('drafts')->insert([
            'user_id' => $userId,
            'identifier' => 'form.checkout',
            'payload' => json_encode(['step' => 2]),
            'expires_at' => now()->addDay(),
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        $this->simulateVpsPartialDraftsTable();
        $this->unregisterDraftsMigrations();

        $this->artisanExitOk('migrate', ['--force' => true]);

        $this->assertSame(1, DB::table('drafts')->count());
        $row = DB::table('drafts')->where('identifier', 'form.checkout')->first();
        $this->assertNotNull($row);
        $this->assertSame((int) $userId, (int) $row->user_id);
    }

    public function test_repair_rejects_orphan_drafts(): void
    {
        $this->assertSafeDisposableDatabase();
        $this->artisanExitOk('migrate:fresh', ['--force' => true]);

        $this->simulateVpsPartialDraftsTable();
        DB::table('drafts')->insert([
            'user_id' => 9_999_999,
            'identifier' => 'orphan',
            'payload' => '{}',
            'expires_at' => null,
            'created_at' => now(),
            'updated_at' => now(),
        ]);
        $this->unregisterDraftsMigrations();

        try {
            Artisan::call('migrate', ['--force' => true]);
            $this->fail('Esperava falha da migration repair_drafts por user_id órfão.');
        } catch (\RuntimeException $e) {
            $this->assertStringContainsString('órfão', $e->getMessage());
        }
    }

    public function test_repair_rejects_duplicate_user_identifier(): void
    {
        $this->assertSafeDisposableDatabase();
        $this->artisanExitOk('migrate:fresh', ['--force' => true]);

        $userId = User::factory()->create(['email' => 'dup@nexshape.test'])->id;

        $this->simulateVpsPartialDraftsTable();
        foreach (['a', 'b'] as $suffix) {
            DB::table('drafts')->insert([
                'user_id' => $userId,
                'identifier' => 'same-id',
                'payload' => json_encode(['n' => $suffix]),
                'expires_at' => null,
                'created_at' => now(),
                'updated_at' => now(),
            ]);
        }
        $this->unregisterDraftsMigrations();

        try {
            Artisan::call('migrate', ['--force' => true]);
            $this->fail('Esperava falha da migration repair_drafts por par duplicado (user_id, identifier).');
        } catch (\RuntimeException $e) {
            $this->assertStringContainsString('duplicado', mb_strtolower($e->getMessage()));
        }
    }

    /**
     * @return array{columns: array<string, string>, indexes: list<array{name: string, unique: bool, columns: list<string>}>, fk: ?array{name: string, delete_rule: string, ref_table: string, ref_column: string}}
     */
    private function captureDraftsStructure(): array
    {
        $columns = [];
        foreach (DB::select(
            'SELECT COLUMN_NAME, COLUMN_TYPE, IS_NULLABLE
             FROM information_schema.COLUMNS
             WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ?
             ORDER BY ORDINAL_POSITION',
            ['drafts']
        ) as $col) {
            $columns[(string) $col->COLUMN_NAME] = strtolower((string) $col->COLUMN_TYPE)
                .':'.strtoupper((string) $col->IS_NULLABLE);
        }

        $stats = DB::select(
            'SELECT INDEX_NAME, COLUMN_NAME, NON_UNIQUE, SEQ_IN_INDEX
             FROM information_schema.STATISTICS
             WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ?
             ORDER BY INDEX_NAME, SEQ_IN_INDEX',
            ['drafts']
        );

        $indexes = [];
        $grouped = [];
        foreach ($stats as $row) {
            $grouped[$row->INDEX_NAME][] = $row;
        }
        foreach ($grouped as $name => $entries) {
            usort($entries, fn ($a, $b) => (int) $a->SEQ_IN_INDEX <=> (int) $b->SEQ_IN_INDEX);
            $indexes[] = [
                'name' => (string) $name,
                'unique' => (int) $entries[0]->NON_UNIQUE === 0,
                'columns' => array_map(fn ($e) => (string) $e->COLUMN_NAME, $entries),
            ];
        }

        $fkRow = DB::selectOne(
            'SELECT rc.CONSTRAINT_NAME, rc.DELETE_RULE,
                    kcu.REFERENCED_TABLE_NAME, kcu.REFERENCED_COLUMN_NAME
             FROM information_schema.REFERENTIAL_CONSTRAINTS rc
             INNER JOIN information_schema.KEY_COLUMN_USAGE kcu
               ON rc.CONSTRAINT_SCHEMA = kcu.CONSTRAINT_SCHEMA
              AND rc.CONSTRAINT_NAME = kcu.CONSTRAINT_NAME
              AND rc.TABLE_NAME = kcu.TABLE_NAME
             WHERE rc.CONSTRAINT_SCHEMA = DATABASE()
               AND rc.TABLE_NAME = ?
               AND kcu.COLUMN_NAME = ?',
            ['drafts', 'user_id']
        );

        $fk = null;
        if ($fkRow !== null) {
            $fk = [
                'name' => (string) $fkRow->CONSTRAINT_NAME,
                'delete_rule' => strtoupper((string) $fkRow->DELETE_RULE),
                'ref_table' => strtolower((string) $fkRow->REFERENCED_TABLE_NAME),
                'ref_column' => strtolower((string) $fkRow->REFERENCED_COLUMN_NAME),
            ];
        }

        return [
            'columns' => $columns,
            'indexes' => $indexes,
            'fk' => $fk,
        ];
    }

    /**
     * @param  array{columns: array<string, string>, indexes: list<array{name: string, unique: bool, columns: list<string>}>, fk: ?array}  $expected
     * @param  array{columns: array<string, string>, indexes: list<array{name: string, unique: bool, columns: list<string>}>, fk: ?array}  $actual
     */
    private function assertDraftsStructuresEquivalent(array $expected, array $actual): void
    {
        $this->assertSame($expected['columns'], $actual['columns'], 'Colunas drafts divergem entre fresh e recuperado.');

        $normalizeIndex = fn (array $idx) => [
            'unique' => $idx['unique'],
            'columns' => $idx['columns'],
        ];
        $expectedIdx = collect($expected['indexes'])->map($normalizeIndex)->sortBy(fn ($i) => implode(',', $i['columns']))->values()->all();
        $actualIdx = collect($actual['indexes'])->map($normalizeIndex)->sortBy(fn ($i) => implode(',', $i['columns']))->values()->all();
        $this->assertSame($expectedIdx, $actualIdx, 'Índices efetivos (colunas + unicidade) divergem.');

        $this->assertSame($expected['fk'], $actual['fk'], 'FK user_id diverge.');
    }

    private function assertDraftsConstraintDetails(): void
    {
        $userCol = DB::selectOne(
            'SELECT COLUMN_TYPE, IS_NULLABLE FROM information_schema.COLUMNS
             WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND COLUMN_NAME = ?',
            ['drafts', 'user_id']
        );
        $this->assertSame('int unsigned', strtolower((string) $userCol->COLUMN_TYPE));
        $this->assertSame('NO', strtoupper((string) $userCol->IS_NULLABLE));

        $fk = DB::selectOne(
            'SELECT rc.DELETE_RULE FROM information_schema.REFERENTIAL_CONSTRAINTS rc
             WHERE rc.CONSTRAINT_SCHEMA = DATABASE()
               AND rc.TABLE_NAME = ?
               AND rc.CONSTRAINT_NAME = ?',
            ['drafts', 'drafts_user_id_foreign']
        );
        $this->assertNotNull($fk);
        $this->assertSame('CASCADE', strtoupper((string) $fk->DELETE_RULE));

        $this->assertTrue($this->indexExistsWithColumns('drafts', ['identifier'], false));
        $this->assertTrue($this->indexExistsWithColumns('drafts', ['expires_at'], false));
        $this->assertTrue($this->indexExistsWithColumns('drafts', ['user_id', 'identifier'], true));

        try {
            DB::table('drafts')->insert([
                'user_id' => 999_999,
                'identifier' => 'should-fail-fk',
                'payload' => '{}',
                'expires_at' => null,
                'created_at' => now(),
                'updated_at' => now(),
            ]);
            $this->fail('Esperava violação de FK ao inserir user_id órfão em drafts.');
        } catch (QueryException $e) {
            $this->assertMatchesRegularExpression('/foreign key|1452/i', $e->getMessage());
        }
    }

    /**
     * @param  list<string>  $columns
     */
    private function indexExistsWithColumns(string $table, array $columns, bool $unique): bool
    {
        $stats = DB::select(
            'SELECT INDEX_NAME, COLUMN_NAME, NON_UNIQUE, SEQ_IN_INDEX
             FROM information_schema.STATISTICS
             WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ?',
            [$table]
        );
        $byIndex = [];
        foreach ($stats as $row) {
            $byIndex[$row->INDEX_NAME][] = $row;
        }
        foreach ($byIndex as $entries) {
            $isUnique = (int) $entries[0]->NON_UNIQUE === 0;
            if ($isUnique !== $unique) {
                continue;
            }
            usort($entries, fn ($a, $b) => (int) $a->SEQ_IN_INDEX <=> (int) $b->SEQ_IN_INDEX);
            $cols = array_map(fn ($e) => (string) $e->COLUMN_NAME, $entries);
            if ($cols === $columns) {
                return true;
            }
        }

        return false;
    }

    private function simulateVpsPartialDraftsTable(): void
    {
        if ($this->foreignKeyExists('drafts', 'drafts_user_id_foreign')) {
            DB::statement('ALTER TABLE drafts DROP FOREIGN KEY drafts_user_id_foreign');
        }

        foreach (['drafts_identifier_index', 'drafts_expires_at_index'] as $index) {
            if ($this->indexNameExists('drafts', $index)) {
                DB::statement("ALTER TABLE drafts DROP INDEX `{$index}`");
            }
        }

        if ($this->indexNameExists('drafts', 'drafts_user_id_identifier_unique')) {
            DB::statement('ALTER TABLE drafts DROP INDEX drafts_user_id_identifier_unique');
        }

        DB::statement('ALTER TABLE drafts MODIFY user_id BIGINT UNSIGNED NOT NULL');
    }

    private function unregisterDraftsMigrations(): void
    {
        DB::table('migrations')
            ->whereIn('migration', [self::DRAFTS_MIGRATION, self::REPAIR_MIGRATION])
            ->delete();
    }

    private function foreignKeyExists(string $table, string $name): bool
    {
        return DB::selectOne(
            'SELECT CONSTRAINT_NAME FROM information_schema.TABLE_CONSTRAINTS
             WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND CONSTRAINT_NAME = ? AND CONSTRAINT_TYPE = ?',
            [$table, $name, 'FOREIGN KEY']
        ) !== null;
    }

    private function indexNameExists(string $table, string $name): bool
    {
        return DB::selectOne(
            'SELECT INDEX_NAME FROM information_schema.STATISTICS
             WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND INDEX_NAME = ? LIMIT 1',
            [$table, $name]
        ) !== null;
    }
}