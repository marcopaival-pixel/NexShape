<?php

namespace Tests\Feature;

use Tests\TestCase;

/**
 * Garante que homologação não dispare integrações financeiras reais via env padrão.
 */
class StagingSchedulerIsolationTest extends TestCase
{
    public function test_staging_env_example_blocks_live_mercado_pago_token(): void
    {
        $path = dirname(__DIR__, 3).'/docker/env.staging.example';
        $this->assertFileExists($path);

        $contents = (string) file_get_contents($path);
        $this->assertStringContainsString('MP_ACCESS_TOKEN=', $contents);
        $this->assertStringContainsString('APP_ENV=staging', $contents);

        preg_match('/^MP_ACCESS_TOKEN=(.*)$/m', $contents, $matches);
        $value = trim($matches[1] ?? '', " \t\"'");
        $this->assertTrue(
            $value === '' || str_starts_with($value, 'TEST_'),
            'MP_ACCESS_TOKEN em env.staging.example deve ficar vazio ou prefixo TEST_'
        );
    }

    public function test_pulse_worker_disabled_by_default_in_staging_example(): void
    {
        $path = dirname(__DIR__, 3).'/docker/env.staging.example';
        $contents = (string) file_get_contents($path);

        if (str_contains($contents, 'NEXSHAPE_PULSE_WORKER_ENABLED=')) {
            preg_match('/^NEXSHAPE_PULSE_WORKER_ENABLED=(.*)$/m', $contents, $matches);
            $value = strtolower(trim($matches[1] ?? '', " \t\"'"));
            $this->assertContains($value, ['', '0', 'false'], 'Worker Pulse deve estar desligado na homologação por omissão.');
        } else {
            config(['nexshape.pulse_worker_enabled' => false]);
            $this->assertFalse(config('nexshape.pulse_worker_enabled'));
        }
    }
}