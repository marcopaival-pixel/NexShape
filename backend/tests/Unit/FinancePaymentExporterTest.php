<?php

namespace Tests\Unit;

use App\Models\Payment;
use App\Models\User;
use App\Services\FinanceHub\FinancePaymentExporter;
use Illuminate\Support\Carbon;
use Tests\TestCase;

class FinancePaymentExporterTest extends TestCase
{
    public function test_maps_payment_to_canonical_record(): void
    {
        $user = new User(['id' => 10, 'academy_company_id' => 42]);
        $payment = new Payment([
            'id' => 99,
            'gateway' => 'mercadopago',
            'gateway_id' => 'mp-123',
            'amount' => '150.50',
            'fee_amount' => '4.50',
            'net_amount' => '146.00',
            'currency' => 'brl',
            'status' => 'paid',
        ]);
        $payment->id = 99;
        $payment->setRelation('user', $user);
        $payment->updated_at = Carbon::parse('2026-01-15T12:00:00-03:00');

        $record = (new FinancePaymentExporter)->toCanonicalRecord($payment);

        $this->assertSame('company:42:payment:mercadopago:mp-123', $record['external_key']);
        $this->assertSame('confirmed', $record['status']);
        $this->assertSame('15050', $record['amount_minor']);
        $this->assertSame('450', $record['fee_minor']);
        $this->assertSame('14600', $record['net_minor']);
        $this->assertSame('BRL', $record['currency']);
        $this->assertSame('own_revenue', $record['scope']);
    }

    public function test_maps_cancelled_and_refunded_states(): void
    {
        $exporter = new FinancePaymentExporter;
        $payment = new Payment([
            'gateway' => 'mp',
            'gateway_id' => 'x',
            'amount' => 10,
            'status' => 'cancelled',
        ]);
        $payment->setRelation('user', new User(['academy_company_id' => 1]));
        $payment->updated_at = now();

        $this->assertSame('cancelled', $exporter->toCanonicalRecord($payment)['status']);

        $payment->status = 'refunded';
        $this->assertSame('reversed', $exporter->toCanonicalRecord($payment)['status']);
    }

    public function test_cursor_round_trip(): void
    {
        $exporter = new FinancePaymentExporter;
        $payment = new Payment;
        $payment->id = 7;
        $payment->updated_at = Carbon::parse('2026-01-01T00:00:00Z');

        $cursor = $exporter->encodeCursor($payment);
        [$at, $id] = $exporter->decodeCursor($cursor);

        $this->assertSame(7, $id);
        $this->assertNotNull($at);
    }
}