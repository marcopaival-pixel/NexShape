<?php

namespace Tests\Unit\FinanceHub;

use App\Models\Payment;
use App\Models\PaymentWebhookLog;
use App\Services\FinanceHub\FinanceHubEligibilityService;
use Tests\TestCase;

class FinanceHubEligibilityServiceTest extends TestCase
{
    private FinanceHubEligibilityService $service;

    protected function setUp(): void
    {
        parent::setUp();
        $this->service = new FinanceHubEligibilityService;
    }

    public function test_classifies_synthetic_webhook_by_external_id_prefix(): void
    {
        $attrs = $this->service->classifyWebhookLogAttributes('synthetic_test_mp_123', []);

        $this->assertTrue($attrs['is_synthetic']);
        $this->assertFalse($attrs['finance_hub_eligible']);
    }

    public function test_classifies_synthetic_payment_from_payload(): void
    {
        $attrs = $this->service->classifyPaymentAttributes('live-9988', [
            'synthetic' => true,
            'finance_hub_eligible' => false,
        ], 'mercadopago');

        $this->assertSame(FinanceHubEligibilityService::ORIGIN_SYNTHETIC, $attrs['data_origin']);
        $this->assertFalse($attrs['finance_hub_eligible']);
    }

    public function test_live_payment_without_markers_is_eligible(): void
    {
        $attrs = $this->service->classifyPaymentAttributes('pay-prod-abc', ['live_mode' => true], 'mercadopago');

        $this->assertTrue($attrs['finance_hub_eligible']);
        $this->assertSame(FinanceHubEligibilityService::ORIGIN_LIVE, $attrs['data_origin']);
    }

    public function test_sandbox_payment_excluded_by_default(): void
    {
        config(['services.finance_hub.export_sandbox_payments' => false]);

        $attrs = $this->service->classifyPaymentAttributes('12345', ['live_mode' => false], 'mercadopago');

        $this->assertFalse($attrs['finance_hub_eligible']);
        $this->assertSame(FinanceHubEligibilityService::ORIGIN_SANDBOX, $attrs['data_origin']);
    }

    public function test_refresh_webhook_log_sets_columns(): void
    {
        $log = new PaymentWebhookLog([
            'gateway' => 'stripe',
            'external_id' => 'synthetic_test_cs_99',
            'payload' => ['synthetic' => true],
        ]);

        $this->service->refreshWebhookLog($log);

        $this->assertTrue($log->is_synthetic);
        $this->assertFalse($log->finance_hub_eligible);
    }

    public function test_refresh_payment_marks_test_gateway_ids(): void
    {
        $payment = new Payment([
            'gateway' => 'stripe',
            'gateway_id' => 'cs_test_abc',
            'payload' => [],
        ]);

        $this->service->refreshPayment($payment);

        $this->assertFalse($payment->finance_hub_eligible);
    }
}