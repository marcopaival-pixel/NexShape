<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * NexShape staging (MySQL 8.4 strict): prompt_version VARCHAR(30) rejeita
 * evolution-report-orchestrator:v2 (32 chars) em ai_agent_registry e quebra
 * app:catalog:seed no AiGovernanceSeeder após ~23 agentes.
 */
return new class extends Migration
{
    /** @var list<array{table: string, column: string}> */
    private const VERSION_COLUMNS = [
        ['table' => 'ai_agent_registry', 'column' => 'prompt_version'],
        ['table' => 'ai_agent_registry', 'column' => 'schema_version'],
        ['table' => 'ai_execution_logs', 'column' => 'prompt_version'],
        ['table' => 'ai_execution_logs', 'column' => 'schema_version'],
        ['table' => 'evolution_reports', 'column' => 'prompt_version'],
        ['table' => 'evolution_reports', 'column' => 'schema_version'],
    ];

    private const TARGET_LENGTH = 128;

    public function up(): void
    {
        if (Schema::getConnection()->getDriverName() !== 'mysql') {
            return;
        }

        foreach (self::VERSION_COLUMNS as $target) {
            $this->expandColumnIfNeeded($target['table'], $target['column']);
        }
    }

    public function down(): void
    {
        if (Schema::getConnection()->getDriverName() !== 'mysql') {
            return;
        }

        foreach (self::VERSION_COLUMNS as $target) {
            if (! Schema::hasTable($target['table']) || ! Schema::hasColumn($target['table'], $target['column'])) {
                continue;
            }

            $meta = $this->columnMeta($target['table'], $target['column']);
            if ($meta === null) {
                continue;
            }

            $length = $this->varcharLength($meta->COLUMN_TYPE);
            if ($length !== self::TARGET_LENGTH) {
                continue;
            }

            $this->guardAgainstTruncationOnDowngrade($target['table'], $target['column']);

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

    private function expandColumnIfNeeded(string $table, string $column): void
    {
        if (! Schema::hasTable($table) || ! Schema::hasColumn($table, $column)) {
            return;
        }

        $meta = $this->columnMeta($table, $column);
        if ($meta === null) {
            return;
        }

        $length = $this->varcharLength($meta->COLUMN_TYPE);
        if ($length !== null && $length >= self::TARGET_LENGTH) {
            return;
        }

        $nullable = strtoupper((string) $meta->IS_NULLABLE) === 'YES' ? 'NULL' : 'NOT NULL';
        $default = $nullable === 'NULL' ? 'DEFAULT NULL' : '';
        $collation = $meta->COLLATION_NAME ? ' COLLATE '.(string) $meta->COLLATION_NAME : '';

        DB::statement(sprintf(
            'ALTER TABLE `%s` MODIFY `%s` VARCHAR(%d) %s %s%s',
            $table,
            $column,
            self::TARGET_LENGTH,
            $nullable,
            $default,
            $collation
        ));
    }

    private function columnMeta(string $table, string $column): ?object
    {
        return DB::selectOne(
            'SELECT COLUMN_TYPE, IS_NULLABLE, COLLATION_NAME
             FROM information_schema.COLUMNS
             WHERE TABLE_SCHEMA = DATABASE()
               AND TABLE_NAME = ?
               AND COLUMN_NAME = ?',
            [$table, $column]
        );
    }

    private function varcharLength(string $columnType): ?int
    {
        if (preg_match('/varchar\((\d+)\)/i', $columnType, $m) !== 1) {
            return null;
        }

        return (int) $m[1];
    }

    private function guardAgainstTruncationOnDowngrade(string $table, string $column): void
    {
        $row = DB::selectOne(
            "SELECT MAX(CHAR_LENGTH(`{$column}`)) AS max_len
             FROM `{$table}`
             WHERE `{$column}` IS NOT NULL"
        );

        $maxLen = $row !== null ? (int) $row->max_len : 0;
        if ($maxLen > 30) {
            throw new \RuntimeException(
                "expand_ai_prompt_and_schema_version_columns: down() bloqueado — {$table}.{$column} contém valor com {$maxLen} caracteres (> 30)."
            );
        }
    }
};