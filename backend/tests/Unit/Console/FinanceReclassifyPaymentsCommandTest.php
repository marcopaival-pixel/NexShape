<?php

namespace Tests\Unit\Console;

use Tests\TestCase;

class FinanceReclassifyPaymentsCommandTest extends TestCase
{
    public function test_dry_run_exits_success_without_apply(): void
    {
        if (! \Illuminate\Support\Facades\Schema::hasTable('payments')) {
            $this->markTestSkipped('Tabela payments indisponível.');
        }

        $this->artisan('finance:reclassify-payments')
            ->expectsOutputToContain('dry-run')
            ->assertExitCode(0);
    }
}