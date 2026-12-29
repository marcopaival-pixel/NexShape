<?php

namespace Tests\Feature;

use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use PHPUnit\Framework\Attributes\Group;
use Tests\TestCase;

/**
 * Cadeia completa de migrations em MySQL 8.4 (CI). Fora do grupo mysql, não executa.
 */
#[Group('mysql')]
class MysqlMigrationChainTest extends TestCase
{
    public function test_fresh_migrations_complete_without_pending(): void
    {
        if (config('database.default') !== 'mysql') {
            $this->markTestSkipped('Requer DB_CONNECTION=mysql (job CI dedicado).');
        }

        Artisan::call('migrate:fresh', ['--force' => true]);
        $this->assertSame(0, Artisan::call('migrate', ['--force' => true]));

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
        if (config('database.default') !== 'mysql') {
            $this->markTestSkipped('Requer DB_CONNECTION=mysql (job CI dedicado).');
        }

        Artisan::call('migrate:fresh', ['--force' => true]);
        $this->assertSame(0, Artisan::call('migrate', ['--force' => true]));
        $this->assertSame(0, Artisan::call('migrate', ['--force' => true]));
    }

    public function test_drafts_user_id_matches_users_primary_key(): void
    {
        if (config('database.default') !== 'mysql') {
            $this->markTestSkipped('Requer DB_CONNECTION=mysql (job CI dedicado).');
        }

        if (! Schema::hasTable('drafts')) {
            Artisan::call('migrate', ['--force' => true]);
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
        if (config('database.default') !== 'mysql') {
            $this->markTestSkipped('Requer DB_CONNECTION=mysql (job CI dedicado).');
        }

        Artisan::call('migrate:fresh', ['--force' => true]);

        if (DB::table('users')->count() > 0) {
            $this->markTestSkipped('Seed sintético exige users vazio após fresh.');
        }

        $this->assertSame(0, Artisan::call('db:seed', [
            '--class' => 'Database\\Seeders\\SyntheticSmokeSeeder',
            '--force' => true,
        ]));

        $this->assertGreaterThan(0, DB::table('users')->count());
    }
}