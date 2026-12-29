#!/usr/bin/env php
<?php

/**
 * Análise estática de migrations Laravel: detecta FKs declaradas com tipos
 * provavelmente incompatíveis com a chave primária conhecida da tabela referenciada.
 *
 * Uso: php scripts/audit_migration_foreign_keys.php
 */

declare(strict_types=1);

$migrationsDir = dirname(__DIR__) . '/database/migrations';
$files = glob($migrationsDir . '/*.php') ?: [];
sort($files);

/** @var array<string, string> $pkTypes table => mysql-ish type */
$pkTypes = [
    'users' => 'int_unsigned',
    'conversations' => 'int_unsigned',
    'communication_groups' => 'int_unsigned',
];

/** @var list<array{file: string, issue: string, severity: string}> $issues */
$issues = [];

foreach ($files as $file) {
    $base = basename($file);
    $content = file_get_contents($file);
    if ($content === false) {
        continue;
    }

    if (preg_match_all(
        "/Schema::create\(\s*['\"]([^'\"]+)['\"]/",
        $content,
        $creates,
        PREG_OFFSET_CAPTURE
    )) {
        foreach ($creates[1] as $match) {
            $table = $match[0];
            $pkTypes[$table] = inferPrimaryKeyType($content, $table);
        }
    }

    if (preg_match("/foreignId\(\s*['\"]user_id['\"]\s*\)->constrained\(\)/", $content)) {
        $issues[] = [
            'file' => $base,
            'severity' => 'error',
            'issue' => "foreignId('user_id')->constrained() gera BIGINT; users.id é INT UNSIGNED",
        ];
    }

    if (preg_match_all(
        "/->foreign\(\s*['\"]([^'\"]+)['\"]\s*\)->references\(\s*['\"]id['\"]\s*\)->on\(\s*['\"]([^'\"]+)['\"]\s*\)/",
        $content,
        $fks,
        PREG_SET_ORDER
    )) {
        foreach ($fks as $fk) {
            [, $column, $refTable] = $fk;
            $colType = inferColumnType($content, $column);
            $refPk = $pkTypes[$refTable] ?? 'bigint_unsigned';
            if ($colType !== null && ! typesCompatible($colType, $refPk)) {
                $issues[] = [
                    'file' => $base,
                    'severity' => 'error',
                    'issue' => "FK {$column} ({$colType}) -> {$refTable}.id ({$refPk})",
                ];
            }
        }
    }

    if (preg_match_all(
        '#foreignId\(\s*[\'"]([^\'"]+)[\'"]\s*\)->constrained\(\s*(?:[\'"]([^\'"]+)[\'"])?\s*\)#',
        $content,
        $foreignIds,
        PREG_SET_ORDER
    )) {
        foreach ($foreignIds as $fid) {
            $column = $fid[1];
            $refTable = ($fid[2] ?? '') !== '' ? $fid[2] : guessTableFromColumn($column);
            $refPk = $pkTypes[$refTable] ?? 'bigint_unsigned';
            if (! typesCompatible('bigint_unsigned', $refPk)) {
                $issues[] = [
                    'file' => $base,
                    'severity' => 'error',
                    'issue' => "foreignId('{$column}') -> {$refTable}.id ({$refPk})",
                ];
            }
        }
    }
}

echo 'Migrations analisadas: ' . count($files) . PHP_EOL;
echo 'Tabelas com PK inferida: ' . count($pkTypes) . PHP_EOL;

$errors = array_filter($issues, fn (array $i) => $i['severity'] === 'error');
echo 'Incompatibilidades (error): ' . count($errors) . PHP_EOL . PHP_EOL;

foreach ($errors as $item) {
    echo "[{$item['severity']}] {$item['file']}: {$item['issue']}" . PHP_EOL;
}

exit(count($errors) > 0 ? 1 : 0);

function inferPrimaryKeyType(string $content, string $table): string
{
    $pattern = "/Schema::create\(\s*['\"]".preg_quote($table, '/')."['\"][\s\S]*?function\s*\([^)]*\)\s*\{([\s\S]*?)\}\s*\)\s*;/";
    if (! preg_match($pattern, $content, $block)) {
        return 'bigint_unsigned';
    }
    $body = $block[1];
    if (preg_match('/\$table->increments\(\s*[\'"]id[\'"]\s*\)/', $body)) {
        return 'int_unsigned';
    }
    if (preg_match('/\$table->id\(\)/', $body) || preg_match('/bigIncrements/', $body)) {
        return 'bigint_unsigned';
    }

    return 'bigint_unsigned';
}

function inferColumnType(string $content, string $column): ?string
{
    $escaped = preg_quote($column, '/');
    if (preg_match("/unsignedInteger\(\s*['\"]{$escaped}['\"]\s*\)/", $content)) {
        return 'int_unsigned';
    }
    if (preg_match("/unsignedBigInteger\(\s*['\"]{$escaped}['\"]\s*\)/", $content)) {
        return 'bigint_unsigned';
    }
    if (preg_match("/foreignId\(\s*['\"]{$escaped}['\"]\s*\)/", $content)) {
        return 'bigint_unsigned';
    }
    if (preg_match("/integer\(\s*['\"]{$escaped}['\"]\s*\)/", $content)) {
        return 'int_signed';
    }

    return null;
}

function guessTableFromColumn(string $column): string
{
    if (str_ends_with($column, '_id')) {
        $base = substr($column, 0, -3);

        return str_replace('_', '', $base) === $base ? $base.'s' : $base;
    }

    return $column;
}

function typesCompatible(string $fk, string $pk): bool
{
    if ($fk === $pk) {
        return true;
    }
    // int_signed FK to int_unsigned PK is also invalid on MySQL strict
    if ($fk === 'int_signed' && $pk === 'int_unsigned') {
        return false;
    }

    return $fk === $pk;
}