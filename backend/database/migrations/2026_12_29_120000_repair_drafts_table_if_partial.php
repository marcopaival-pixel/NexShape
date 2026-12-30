<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * Recuperação quando create_drafts falhou no MySQL mas deixou a tabela com colunas
 * porém sem FK/índices (cenário comprovado em nexshape_staging) ou user_id BIGINT incompatível.
 */
return new class extends Migration
{
    private const TABLE = 'drafts';

    /** Colunas da migration 2026_07_28_175902_create_drafts_table. */
    private const REQUIRED_COLUMNS = [
        'id',
        'user_id',
        'identifier',
        'payload',
        'expires_at',
        'created_at',
        'updated_at',
    ];

    public function up(): void
    {
        if (Schema::getConnection()->getDriverName() !== 'mysql') {
            return;
        }

        if (! Schema::hasTable(self::TABLE) || ! Schema::hasTable('users')) {
            return;
        }

        foreach (self::REQUIRED_COLUMNS as $column) {
            if (! Schema::hasColumn(self::TABLE, $column)) {
                throw new \RuntimeException(
                    'repair_drafts: estrutura incompleta ou inesperada — coluna ausente: '.self::TABLE.'.'.$column
                );
            }
        }

        $userColumn = $this->fetchUserIdColumn();
        if ($userColumn === null) {
            return;
        }

        $this->guardUnexpectedUserIdForeignKeys();

        if (! $this->structureNeedsRepair($userColumn)) {
            return;
        }

        $this->assertRepairableDraftData();

        $fk = $this->foreignKeyOnUserId();
        if ($fk !== null && $this->foreignKeyNeedsReplacement($fk)) {
            Schema::table(self::TABLE, function (Blueprint $table) use ($fk) {
                $table->dropForeign($fk->CONSTRAINT_NAME);
            });
            $fk = null;
        }

        if (! $this->userIdColumnIsCorrect($userColumn)) {
            DB::statement('ALTER TABLE drafts MODIFY user_id INT UNSIGNED NOT NULL');
            $userColumn = $this->fetchUserIdColumn();
        }

        if ($this->foreignKeyOnUserId() === null) {
            Schema::table(self::TABLE, function (Blueprint $table) {
                $table->foreign('user_id')->references('id')->on('users')->cascadeOnDelete();
            });
        }

        if (! $this->hasIndexCoveringColumns(['identifier'], unique: false)) {
            Schema::table(self::TABLE, function (Blueprint $table) {
                $table->index('identifier');
            });
        }

        if (! $this->hasIndexCoveringColumns(['expires_at'], unique: false)) {
            Schema::table(self::TABLE, function (Blueprint $table) {
                $table->index('expires_at');
            });
        }

        if (! $this->hasIndexCoveringColumns(['user_id', 'identifier'], unique: true)) {
            Schema::table(self::TABLE, function (Blueprint $table) {
                $table->unique(['user_id', 'identifier']);
            });
        }

        $userColumn = $this->fetchUserIdColumn();
        if ($userColumn === null || $this->structureNeedsRepair($userColumn)) {
            throw new \RuntimeException(
                'repair_drafts: a estrutura de drafts permanece incorreta após o reparo; inspecione índices e FK manualmente.'
            );
        }
    }

    public function down(): void
    {
        // Reparo irreversível de forma segura em staging; não reverter para BIGINT.
    }

    private function fetchUserIdColumn(): ?object
    {
        return DB::selectOne(
            'SELECT COLUMN_TYPE, IS_NULLABLE
             FROM information_schema.COLUMNS
             WHERE TABLE_SCHEMA = DATABASE()
               AND TABLE_NAME = ?
               AND COLUMN_NAME = ?',
            [self::TABLE, 'user_id']
        );
    }

    private function structureNeedsRepair(object $userColumn): bool
    {
        if (! $this->userIdColumnIsCorrect($userColumn)) {
            return true;
        }

        $fk = $this->foreignKeyOnUserId();
        if ($fk === null || $this->foreignKeyNeedsReplacement($fk)) {
            return true;
        }

        if (! $this->hasIndexCoveringColumns(['identifier'], unique: false)) {
            return true;
        }

        if (! $this->hasIndexCoveringColumns(['expires_at'], unique: false)) {
            return true;
        }

        return ! $this->hasIndexCoveringColumns(['user_id', 'identifier'], unique: true);
    }

    private function userIdColumnIsCorrect(object $column): bool
    {
        $type = strtolower((string) $column->COLUMN_TYPE);
        $nullable = strtoupper((string) $column->IS_NULLABLE) === 'YES';

        return $type === 'int unsigned' && ! $nullable;
    }

    private function foreignKeyOnUserId(): ?object
    {
        return DB::selectOne(
            'SELECT rc.CONSTRAINT_NAME, rc.DELETE_RULE, rc.UPDATE_RULE,
                    kcu.REFERENCED_TABLE_NAME, kcu.REFERENCED_COLUMN_NAME
             FROM information_schema.REFERENTIAL_CONSTRAINTS rc
             INNER JOIN information_schema.KEY_COLUMN_USAGE kcu
               ON rc.CONSTRAINT_SCHEMA = kcu.CONSTRAINT_SCHEMA
              AND rc.CONSTRAINT_NAME = kcu.CONSTRAINT_NAME
              AND rc.TABLE_NAME = kcu.TABLE_NAME
             WHERE rc.CONSTRAINT_SCHEMA = DATABASE()
               AND rc.TABLE_NAME = ?
               AND kcu.COLUMN_NAME = ?
               AND kcu.REFERENCED_TABLE_NAME IS NOT NULL',
            [self::TABLE, 'user_id']
        );
    }

    private function guardUnexpectedUserIdForeignKeys(): void
    {
        $constraints = DB::select(
            'SELECT rc.CONSTRAINT_NAME, kcu.REFERENCED_TABLE_NAME, kcu.REFERENCED_COLUMN_NAME
             FROM information_schema.REFERENTIAL_CONSTRAINTS rc
             INNER JOIN information_schema.KEY_COLUMN_USAGE kcu
               ON rc.CONSTRAINT_SCHEMA = kcu.CONSTRAINT_SCHEMA
              AND rc.CONSTRAINT_NAME = kcu.CONSTRAINT_NAME
              AND rc.TABLE_NAME = kcu.TABLE_NAME
             WHERE rc.CONSTRAINT_SCHEMA = DATABASE()
               AND rc.TABLE_NAME = ?
               AND kcu.COLUMN_NAME = ?
               AND kcu.REFERENCED_TABLE_NAME IS NOT NULL',
            [self::TABLE, 'user_id']
        );

        if (count($constraints) > 1) {
            $names = collect($constraints)->pluck('CONSTRAINT_NAME')->implode(', ');
            throw new \RuntimeException(
                'repair_drafts: múltiplas FK em drafts.user_id ('.$names.'); resolva manualmente antes de migrar.'
            );
        }

        foreach ($constraints as $constraint) {
            if (strtolower((string) $constraint->REFERENCED_TABLE_NAME) !== 'users'
                || strtolower((string) $constraint->REFERENCED_COLUMN_NAME) !== 'id') {
                throw new \RuntimeException(
                    'repair_drafts: FK inesperada em user_id referenciando '
                    .$constraint->REFERENCED_TABLE_NAME.'.'.$constraint->REFERENCED_COLUMN_NAME
                    .'; esperado users.id.'
                );
            }
        }
    }

    private function foreignKeyNeedsReplacement(object $fk): bool
    {
        return strtoupper((string) $fk->DELETE_RULE) !== 'CASCADE'
            || strtolower((string) $fk->REFERENCED_TABLE_NAME) !== 'users'
            || strtolower((string) $fk->REFERENCED_COLUMN_NAME) !== 'id';
    }

    /**
     * @param  list<string>  $columns
     */
    private function hasIndexCoveringColumns(array $columns, bool $unique): bool
    {
        $stats = DB::select(
            'SELECT INDEX_NAME, COLUMN_NAME, NON_UNIQUE, SEQ_IN_INDEX
             FROM information_schema.STATISTICS
             WHERE TABLE_SCHEMA = DATABASE()
               AND TABLE_NAME = ?
             ORDER BY INDEX_NAME, SEQ_IN_INDEX',
            [self::TABLE]
        );

        $byIndex = [];
        foreach ($stats as $row) {
            $byIndex[$row->INDEX_NAME][] = $row;
        }

        foreach ($byIndex as $name => $entries) {
            if ($name === 'PRIMARY') {
                continue;
            }

            $isUnique = (int) $entries[0]->NON_UNIQUE === 0;
            if ($isUnique !== $unique) {
                continue;
            }

            usort($entries, fn ($a, $b) => (int) $a->SEQ_IN_INDEX <=> (int) $b->SEQ_IN_INDEX);
            $indexedCols = array_map(fn ($e) => (string) $e->COLUMN_NAME, $entries);

            if ($indexedCols === $columns) {
                return true;
            }
        }

        return false;
    }

    private function assertRepairableDraftData(): void
    {
        $orphans = DB::selectOne(
            'SELECT COUNT(*) AS c
             FROM drafts d
             LEFT JOIN users u ON u.id = d.user_id
             WHERE d.user_id IS NOT NULL AND u.id IS NULL'
        );
        if ((int) $orphans->c > 0) {
            throw new \RuntimeException(
                'repair_drafts: '.(int) $orphans->c.' rascunho(s) com user_id órfão (sem users.id); corrija manualmente — dados não são removidos automaticamente.'
            );
        }

        $duplicatePairs = DB::selectOne(
            'SELECT COUNT(*) AS c FROM (
                SELECT user_id, identifier
                FROM drafts
                GROUP BY user_id, identifier
                HAVING COUNT(*) > 1
            ) dupes'
        );
        if ((int) $duplicatePairs->c > 0) {
            throw new \RuntimeException(
                'repair_drafts: '.(int) $duplicatePairs->c.' par(es) duplicado(s) (user_id, identifier); resolva antes de criar o índice UNIQUE.'
            );
        }

        $outOfRange = DB::selectOne(
            'SELECT COUNT(*) AS c
             FROM drafts
             WHERE user_id IS NOT NULL AND (user_id < 0 OR user_id > 4294967295)'
        );
        if ((int) $outOfRange->c > 0) {
            throw new \RuntimeException(
                'repair_drafts: '.(int) $outOfRange->c.' user_id fora do intervalo INT UNSIGNED; ajuste os dados antes de alterar a coluna.'
            );
        }

        $nullUserIds = DB::table(self::TABLE)->whereNull('user_id')->count();
        if ($nullUserIds > 0) {
            throw new \RuntimeException(
                'repair_drafts: '.$nullUserIds.' rascunho(s) com user_id NULL; preencha ou remova manualmente antes de aplicar NOT NULL.'
            );
        }
    }
};