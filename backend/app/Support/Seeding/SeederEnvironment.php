<?php

namespace App\Support\Seeding;

use Illuminate\Support\Str;
use RuntimeException;

/**
 * Políticas de ambiente para seeders (homologação, produção e desenvolvimento).
 */
final class SeederEnvironment
{
    public static function appEnv(): string
    {
        return (string) config('app.env', 'production');
    }

    public static function isProduction(): bool
    {
        return self::appEnv() === 'production';
    }

    /** Seeders de QA / dados fictícios — permitidos só em local e staging. */
    public static function allowsSyntheticQaSeeders(): bool
    {
        return in_array(self::appEnv(), ['local', 'staging', 'testing'], true);
    }

    /**
     * Metamodelo do Centro de Configuração (entidades/campos admin).
     * Permitido: local, staging, produção e testing (CI).
     */
    public static function allowsConfigurationCenterBootstrap(): bool
    {
        return in_array(self::appEnv(), ['local', 'staging', 'production', 'testing'], true);
    }

    public static function abortUnlessConfigurationCenterEnvironment(string $seederClass): void
    {
        if (self::allowsConfigurationCenterBootstrap()) {
            return;
        }

        throw new RuntimeException(
            sprintf(
                '%s não é permitido em APP_ENV=%s.',
                class_basename($seederClass),
                self::appEnv()
            )
        );
    }

    /**
     * Aborta se o seeder não pode rodar em produção (dados de teste, senhas efêmeras, etc.).
     */
    public static function abortIfProduction(string $seederClass): void
    {
        if (! self::isProduction()) {
            return;
        }

        throw new RuntimeException(
            sprintf('%s não pode ser executado com APP_ENV=production.', class_basename($seederClass))
        );
    }

    public static function abortUnlessQaEnvironment(string $seederClass): void
    {
        if (self::allowsSyntheticQaSeeders()) {
            return;
        }

        throw new RuntimeException(
            sprintf(
                '%s só pode ser executado com APP_ENV em local, staging ou testing (atual: %s).',
                class_basename($seederClass),
                self::appEnv()
            )
        );
    }

    /**
     * Exige variável de ambiente para credenciais bootstrap (staging/produção).
     *
     * @return non-empty-string
     */
    public static function requireBootstrapSecret(string $envKey, string $purpose): string
    {
        $value = trim((string) env($envKey, ''));
        if ($value !== '') {
            return $value;
        }

        if (self::appEnv() === 'local' || self::appEnv() === 'testing') {
            return Str::password(20);
        }

        throw new RuntimeException(
            sprintf(
                'Defina %s no ambiente antes de executar seeders de %s (APP_ENV=%s).',
                $envKey,
                $purpose,
                self::appEnv()
            )
        );
    }

    /**
     * Senha para usuários sintéticos de QA (nunca fixa em staging/produção).
     *
     * @return non-empty-string
     */
    public static function syntheticUserPassword(string $envKey = 'QA_SEED_USER_PASSWORD'): string
    {
        return self::requireBootstrapSecret($envKey, 'usuários sintéticos de QA');
    }
}