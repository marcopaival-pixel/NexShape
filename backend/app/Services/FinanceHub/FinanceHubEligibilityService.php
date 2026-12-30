<?php

namespace App\Services\FinanceHub;

use App\Models\Payment;
use App\Models\PaymentWebhookLog;
use Illuminate\Database\Eloquent\Builder;

/**
 * Classificação interna de registros financeiros exportáveis ao Paiva Finance Hub.
 * Não confiar só em headers ou payload de terceiros — persiste flags no banco ao gravar.
 */
class FinanceHubEligibilityService
{
    public const ORIGIN_LIVE = 'live';

    public const ORIGIN_SANDBOX = 'sandbox';

    public const ORIGIN_SYNTHETIC = 'synthetic';

    public const ORIGIN_QA_SEED = 'qa_seed';

    public const SYNTHETIC_EXTERNAL_PREFIX = 'synthetic_test_';

    /**
     * @param  array<string, mixed>  $payload
     * @return array{finance_hub_eligible: bool, is_synthetic: bool}
     */
    public function classifyWebhookLogAttributes(
        ?string $externalId,
        array $payload = [],
        ?string $gateway = null,
    ): array {
        $isSynthetic = $this->isSyntheticExternalId($externalId)
            || $this->payloadMarksSynthetic($payload)
            || $this->gatewayIdMarksTest($externalId, $gateway);

        $eligible = ! $isSynthetic && ! $this->payloadExcludesFinanceHub($payload);

        return [
            'is_synthetic' => $isSynthetic,
            'finance_hub_eligible' => $eligible,
        ];
    }

    /**
     * @param  array<string, mixed>  $payload
     */
    public function classifyPaymentAttributes(
        string $gatewayId,
        array $payload = [],
        ?string $gateway = null,
        ?string $dataOrigin = null,
    ): array {
        $origin = $dataOrigin ?? self::ORIGIN_LIVE;

        if ($this->gatewayIdMarksTest($gatewayId, $gateway)) {
            $origin = self::ORIGIN_SYNTHETIC;
        }

        if ($this->payloadMarksSynthetic($payload)) {
            $origin = self::ORIGIN_SYNTHETIC;
        }

        if ($this->payloadExcludesFinanceHub($payload)) {
            $origin = $origin === self::ORIGIN_LIVE ? self::ORIGIN_SYNTHETIC : $origin;
        }

        if ($this->isSandboxPayload($payload) && ! $this->exportSandboxPayments()) {
            $origin = self::ORIGIN_SANDBOX;
        }

        $eligible = ! in_array($origin, [self::ORIGIN_SYNTHETIC, self::ORIGIN_QA_SEED], true)
            && ! ($origin === self::ORIGIN_SANDBOX && ! $this->exportSandboxPayments());

        return [
            'data_origin' => $origin,
            'finance_hub_eligible' => $eligible,
        ];
    }

    public function refreshPayment(Payment $payment): void
    {
        $attrs = $this->classifyPaymentAttributes(
            (string) $payment->gateway_id,
            is_array($payment->payload) ? $payment->payload : [],
            (string) $payment->gateway,
            $payment->data_origin ?? null,
        );

        $payment->forceFill($attrs);
    }

    public function refreshWebhookLog(PaymentWebhookLog $log): void
    {
        $attrs = $this->classifyWebhookLogAttributes(
            $log->external_id,
            is_array($log->payload) ? $log->payload : [],
            $log->gateway,
        );

        $log->forceFill($attrs);
    }

    public function isPaymentEligibleForExport(Payment $payment): bool
    {
        if ($payment->finance_hub_eligible === false) {
            return false;
        }

        $this->refreshPayment($payment);

        return (bool) $payment->finance_hub_eligible;
    }

    /** @param Builder<Payment> $query */
    public function scopeEligiblePayments(Builder $query): Builder
    {
        return $query->where('finance_hub_eligible', true)
            ->whereNotIn('data_origin', [self::ORIGIN_SYNTHETIC, self::ORIGIN_QA_SEED]);
    }

    /**
     * @param  array<string, mixed>  $payload
     */
    private function payloadMarksSynthetic(array $payload): bool
    {
        if (filter_var($payload['synthetic'] ?? false, FILTER_VALIDATE_BOOL)) {
            return true;
        }

        $origin = strtolower((string) ($payload['data_origin'] ?? $payload['origin'] ?? ''));

        return in_array($origin, ['synthetic', 'qa_seed', 'test', 'seed'], true);
    }

    /**
     * @param  array<string, mixed>  $payload
     */
    private function payloadExcludesFinanceHub(array $payload): bool
    {
        return filter_var($payload['finance_hub_eligible'] ?? true, FILTER_VALIDATE_BOOL) === false;
    }

    /**
     * @param  array<string, mixed>  $payload
     */
    private function isSandboxPayload(array $payload): bool
    {
        if (array_key_exists('live_mode', $payload) && $payload['live_mode'] === false) {
            return true;
        }

        $env = strtolower((string) ($payload['environment'] ?? ''));

        return $env === 'sandbox' || $env === 'test';
    }

    private function isSyntheticExternalId(?string $externalId): bool
    {
        if ($externalId === null || $externalId === '') {
            return false;
        }

        return str_starts_with(strtolower($externalId), self::SYNTHETIC_EXTERNAL_PREFIX);
    }

    private function gatewayIdMarksTest(?string $id, ?string $gateway): bool
    {
        if ($id === null || $id === '') {
            return false;
        }

        $normalized = strtolower($id);

        foreach (['synthetic_', 'synthetic_test_', 'test_', 'pay_test_', 'cs_test_'] as $prefix) {
            if (str_starts_with($normalized, $prefix)) {
                return true;
            }
        }

        if ($gateway !== null && str_contains($normalized, 'sandbox')) {
            return true;
        }

        return false;
    }

    private function exportSandboxPayments(): bool
    {
        return (bool) config('services.finance_hub.export_sandbox_payments', false);
    }
}