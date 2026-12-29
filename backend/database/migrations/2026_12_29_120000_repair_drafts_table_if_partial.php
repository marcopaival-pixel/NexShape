<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * Recuperação controlada quando create_drafts falhou no MySQL mas deixou a tabela
 * sem FK (cenário raro) ou com user_id BIGINT incompatível com users.id.
 */
return new class extends Migration
{
    public function up(): void
    {
        if (! Schema::hasTable('drafts') || ! Schema::hasTable('users')) {
            return;
        }

        if (! Schema::hasColumn('drafts', 'user_id')) {
            return;
        }

        $driver = Schema::getConnection()->getDriverName();
        if ($driver !== 'mysql') {
            return;
        }

        $column = DB::selectOne(
            'SELECT COLUMN_TYPE, IS_NULLABLE
             FROM information_schema.COLUMNS
             WHERE TABLE_SCHEMA = DATABASE()
               AND TABLE_NAME = ?
               AND COLUMN_NAME = ?',
            ['drafts', 'user_id']
        );

        if ($column === null) {
            return;
        }

        $type = strtolower((string) $column->COLUMN_TYPE);
        $needsTypeFix = str_contains($type, 'bigint');

        $fkExists = DB::selectOne(
            'SELECT CONSTRAINT_NAME FROM information_schema.TABLE_CONSTRAINTS
             WHERE TABLE_SCHEMA = DATABASE()
               AND TABLE_NAME = ?
               AND CONSTRAINT_TYPE = ?
               AND CONSTRAINT_NAME = ?',
            ['drafts', 'FOREIGN KEY', 'drafts_user_id_foreign']
        );

        if (! $needsTypeFix && $fkExists !== null) {
            return;
        }

        if ($fkExists !== null) {
            Schema::table('drafts', function (Blueprint $table) {
                $table->dropForeign('drafts_user_id_foreign');
            });
        }

        if ($needsTypeFix) {
            $nullable = strtoupper((string) $column->IS_NULLABLE) === 'YES' ? 'NULL' : 'NOT NULL';
            DB::statement("ALTER TABLE drafts MODIFY user_id INT UNSIGNED {$nullable}");
        }

        if ($fkExists === null || $needsTypeFix) {
            Schema::table('drafts', function (Blueprint $table) {
                $table->foreign('user_id')->references('id')->on('users')->cascadeOnDelete();
            });
        }
    }

    public function down(): void
    {
        // Reparo irreversível de forma segura em staging; não reverter para BIGINT.
    }
};