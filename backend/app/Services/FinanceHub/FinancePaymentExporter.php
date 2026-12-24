<?php

namespace App\Services\FinanceHub;

use App\Models\Payment;
use Illuminate\Support\Carbon;

class FinancePaymentExporter
{
    public function toCanonicalRecord(Payment $payment): array
    {
        $companyId = $payment->user?->academy_company_id;
        $namespace = $companyId ? "company:{$companyId}" : 'company:unknown';

        return [
            'external_key' => "{$namespace}:payment:{$payment->gateway}:{$payment->gateway_id}",
            'source_version' => (string) $payment->updated_at?->timestamp,
            'source_updated_at' => $payment->updated_at?->toIso8601String(),
            'status' => $this->mapStatus((string) $payment->status),
            'scope' => 'own_revenue',
            'amount_minor' => (string) $this->amountToMinor($payment->amount),
            'fee_minor' => (string) $this->amountToMinor($payment->fee_amount ?? 0),
            'net_minor' => (string) $this->amountToMinor($payment->net_amount ?? $payment->amount),
            'currency' => strtoupper((string) ($payment->currency ?: 'BRL')),
            'confirmed_at' => $this->confirmedAt($payment),
            'gateway' => $payment->gateway,
            'provider_payment_ref' => $payment->gateway_id,
        ];
    }

    private function mapStatus(string $status): string
    {
        $normalized = strtolower($status);

        return match (true) {
            in_array($normalized, ['paid', 'pago', 'approved', 'ativo'], true) => 'confirmed',
            in_array($normalized, ['refunded', 'reversed', 'charged_back'], true) => 'reversed',
            in_array($normalized, ['pending', 'pendente', 'in_process', 'in_mediation'], true) => 'pending',
            in_array($normalized, ['cancelled', 'canceled', 'cancelado', 'rejected', 'failed', 'falhou'], true) => 'cancelled',
            default => $normalized,
        };
    }

    private function amountToMinor(mixed $amount): int
    {
        return (int) round(((float) $amount) * 100);
    }

    private function confirmedAt(Payment $payment): ?string
    {
        if (! in_array(strtolower((string) $payment->status), ['paid', 'pago', 'refunded'], true)) {
            return null;
        }

        return ($payment->updated_at ?? $payment->created_at)?->toIso8601String();
    }

    /**
     * @return array{0: ?Carbon, 1: ?int}
     */
    public function decodeCursor(?string $cursor): array
    {
        if ($cursor === null || $cursor === '') {
            return [null, null];
        }

        $decoded = base64_decode($cursor, true);
        if ($decoded === false || ! str_contains($decoded, '|')) {
            return [null, null];
        }

        [$ts, $id] = explode('|', $decoded, 2);

        return [Carbon::parse($ts), (int) $id];
    }

    public function encodeCursor(Payment $payment): string
    {
        $payload = $payment->updated_at?->toIso8601String().'|'.$payment->id;

        return base64_encode($payload);
    }
}