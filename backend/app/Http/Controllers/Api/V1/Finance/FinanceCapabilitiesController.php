<?php

namespace App\Http\Controllers\Api\V1\Finance;

use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;

class FinanceCapabilitiesController extends Controller
{
    public function __invoke(): JsonResponse
    {
        return response()->json([
            'schema_version' => '1.0',
            'timezone' => config('app.timezone', 'America/Sao_Paulo'),
            'base_currency' => 'BRL',
            'resources' => [
                [
                    'name' => 'payments',
                    'availability' => 'available',
                    'sync_modes' => ['pull', 'webhook_push_to_hub'],
                    'pagination' => ['cursor' => true, 'max_limit' => 100],
                    'notes' => 'Tabela payments (assinaturas/créditos SaaS). Loja PublicShop não incluída.',
                ],
            ],
            'excluded_scopes' => ['third_party_gmv', 'public_shop_orders', 'synthetic_qa_payments', 'sandbox_unless_configured'],
            'eligibility' => [
                'payments_export_filter' => 'finance_hub_eligible=1 AND data_origin NOT IN (synthetic, qa_seed)',
                'synthetic_markers' => [
                    'db_columns' => ['payments.finance_hub_eligible', 'payments.data_origin', 'payment_webhook_logs.is_synthetic'],
                    'external_id_prefix' => 'synthetic_test_',
                    'payload_flags' => ['synthetic', 'finance_hub_eligible'],
                ],
                'sandbox_export' => (bool) config('services.finance_hub.export_sandbox_payments', false),
            ],
        ]);
    }
}