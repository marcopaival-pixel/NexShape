<?php

namespace Tests\Unit\Console;

use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;
use Tests\TestCase;

class FinanceReclassifyPaymentsCommandTest extends TestCase
{
    protected function setUp(): void
    {
        parent::setUp();

        Schema::dropIfExists('payment_webhook_logs');
        Schema::dropIfExists('payments');

        Schema::create('payments', function (Blueprint $table) {
            $table->id();
            $table->unsignedInteger('user_id')->nullable();
            $table->string('gateway')->nullable();
            $table->string('gateway_id')->nullable();
            $table->decimal('amount', 12, 2)->default(0);
            $table->string('status', 32)->default('paid');
            $table->boolean('finance_hub_eligible')->default(true);
            $table->string('data_origin', 32)->default('live');
            $table->json('payload')->nullable();
            $table->timestamps();
            $table->softDeletes();
        });

        Schema::create('payment_webhook_logs', function (Blueprint $table) {
            $table->id();
            $table->string('external_id')->nullable();
            $table->boolean('is_synthetic')->default(false);
            $table->json('payload')->nullable();
            $table->timestamps();
        });
    }

    public function test_dry_run_exits_success_without_apply(): void
    {
        $this->artisan('finance:reclassify-payments')
            ->expectsOutputToContain('dry-run')
            ->assertExitCode(0);
    }
}