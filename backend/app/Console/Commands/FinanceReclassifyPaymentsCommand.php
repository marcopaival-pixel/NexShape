<?php

namespace App\Console\Commands;

use App\Models\Payment;
use App\Models\PaymentWebhookLog;
use App\Services\FinanceHub\FinanceHubEligibilityService;
use Illuminate\Console\Command;
class FinanceReclassifyPaymentsCommand extends Command
{
    protected $signature = 'finance:reclassify-payments
        {--apply : Persistir reclassificação (padrão: dry-run)}
        {--batch=500 : Tamanho do lote}
        {--from= : Data inicial (updated_at), formato Y-m-d}
        {--to= : Data final (updated_at), formato Y-m-d}
        {--company= : academy_company_id do utilizador}
        {--payment= : ID específico de payment}
        {--webhooks : Incluir payment_webhook_logs}';

    protected $description = 'Reclassifica pagamentos e logs conforme FinanceHubEligibilityService (dry-run por padrão).';

    public function handle(FinanceHubEligibilityService $eligibility): int
    {
        $apply = (bool) $this->option('apply');
        $batch = max(1, (int) $this->option('batch'));
        $includeWebhooks = (bool) $this->option('webhooks');

        if (! $apply) {
            $this->info('Modo dry-run — nenhuma alteração será gravada. Use --apply para persistir.');
        }

        $paymentStats = $this->reclassifyPayments($eligibility, $apply, $batch);
        $this->table(
            ['Pagamentos', 'Analisados', 'Alterariam elegibilidade', 'Aplicados'],
            [[
                'payments',
                $paymentStats['processed'],
                $paymentStats['would_change'],
                $paymentStats['applied'],
            ]]
        );

        if ($includeWebhooks) {
            $webhookStats = $this->reclassifyWebhooks($eligibility, $apply, $batch);
            $this->table(
                ['Webhooks', 'Analisados', 'Alterariam flags', 'Aplicados'],
                [[
                    'payment_webhook_logs',
                    $webhookStats['processed'],
                    $webhookStats['would_change'],
                    $webhookStats['applied'],
                ]]
            );
        }

        return self::SUCCESS;
    }

    /**
     * @return array{processed: int, would_change: int, applied: int}
     */
    private function reclassifyPayments(FinanceHubEligibilityService $eligibility, bool $apply, int $batch): array
    {
        $stats = ['processed' => 0, 'would_change' => 0, 'applied' => 0];

        $query = $this->paymentsQuery();

        $query->orderBy('id')->chunkById($batch, function ($payments) use ($eligibility, $apply, &$stats) {
            foreach ($payments as $payment) {
                $stats['processed']++;
                $beforeEligible = (bool) $payment->finance_hub_eligible;
                $beforeOrigin = (string) ($payment->data_origin ?? '');

                $eligibility->refreshPayment($payment);
                $changed = $beforeEligible !== (bool) $payment->finance_hub_eligible
                    || $beforeOrigin !== (string) $payment->data_origin;

                if ($changed) {
                    $stats['would_change']++;
                    if ($apply) {
                        $payment->save();
                        $stats['applied']++;
                    }
                }
            }
        });

        return $stats;
    }

    /**
     * @return array{processed: int, would_change: int, applied: int}
     */
    private function reclassifyWebhooks(FinanceHubEligibilityService $eligibility, bool $apply, int $batch): array
    {
        $stats = ['processed' => 0, 'would_change' => 0, 'applied' => 0];

        PaymentWebhookLog::query()
            ->when($this->option('from'), fn ($q, $from) => $q->where('updated_at', '>=', $from))
            ->when($this->option('to'), fn ($q, $to) => $q->where('updated_at', '<=', $to.' 23:59:59'))
            ->orderBy('id')
            ->chunkById($batch, function ($logs) use ($eligibility, $apply, &$stats) {
                foreach ($logs as $log) {
                    $stats['processed']++;
                    $beforeSynthetic = (bool) $log->is_synthetic;
                    $beforeEligible = (bool) $log->finance_hub_eligible;

                    $eligibility->refreshWebhookLog($log);
                    $changed = $beforeSynthetic !== (bool) $log->is_synthetic
                        || $beforeEligible !== (bool) $log->finance_hub_eligible;

                    if ($changed) {
                        $stats['would_change']++;
                        if ($apply) {
                            $log->save();
                            $stats['applied']++;
                        }
                    }
                }
            });

        return $stats;
    }

    /** @return \Illuminate\Database\Eloquent\Builder<Payment> */
    private function paymentsQuery()
    {
        $query = Payment::query()->withTrashed();

        if ($paymentId = $this->option('payment')) {
            $query->where('id', (int) $paymentId);
        }

        if ($from = $this->option('from')) {
            $query->where('updated_at', '>=', $from);
        }

        if ($to = $this->option('to')) {
            $query->where('updated_at', '<=', $to.' 23:59:59');
        }

        if ($companyId = $this->option('company')) {
            $query->whereIn('user_id', function ($sub) use ($companyId) {
                $sub->select('id')
                    ->from('users')
                    ->where('academy_company_id', (int) $companyId);
            });
        }

        return $query;
    }
}