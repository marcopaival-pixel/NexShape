<?php

namespace App\Services\PublicShop;

use App\Mail\ShopOrderConfirmationMail;
use App\Models\ShopOrder;
use App\Services\MercadoPagoService;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Mail;

class ShopOrderPaymentService
{
    public function __construct(
        private readonly MercadoPagoService $mercadoPago,
        private readonly ShopStockService $stock,
    ) {}

    /**
     * @return array{ok: bool, init_point?: string, error?: string}
     */
    public function createPreferenceForOrder(ShopOrder $order): array
    {
        $token = (string) config('projeto.mp_access_token');
        if ($token === '') {
            return ['ok' => false, 'error' => 'Mercado Pago não configurado (MP_ACCESS_TOKEN).'];
        }

        $items = [];
        foreach ($order->items as $item) {
            $title = $item->product_name;
            if ($item->variant_label) {
                $title .= ' — '.$item->variant_label;
            }
            $items[] = [
                'title' => $title,
                'description' => 'Produto físico NexShape Loja',
                'category_id' => 'others',
                'quantity' => (int) $item->quantity,
                'currency_id' => 'BRL',
                'unit_price' => (float) $item->unit_price,
            ];
        }

        if ((float) $order->shipping_price > 0) {
            $items[] = [
                'title' => 'Frete — '.($order->shipping_method_name ?? 'Entrega'),
                'category_id' => 'others',
                'quantity' => 1,
                'currency_id' => 'BRL',
                'unit_price' => (float) $order->shipping_price,
            ];
        }

        $payload = [
            'items' => $items,
            'payer' => ['email' => $order->guest_email],
            'metadata' => [
                'type' => 'shop_physical',
                'shop_order_id' => $order->id,
            ],
            'external_reference' => 'shop_order:'.$order->id,
            'back_urls' => [
                'success' => $this->mercadoPago->absoluteUrl('loja/pedido/'.$order->tracking_token.'?mp=success'),
                'pending' => $this->mercadoPago->absoluteUrl('loja/pedido/'.$order->tracking_token.'?mp=pending'),
                'failure' => $this->mercadoPago->absoluteUrl('loja/pedido/'.$order->tracking_token.'?mp=failure'),
            ],
            'auto_return' => 'approved',
            'notification_url' => $this->mercadoPago->absoluteUrl('mp/webhook'),
        ];

        $res = $this->mercadoPago->apiRequest('POST', 'https://api.mercadopago.com/checkout/preferences', $token, $payload);
        if (! $res['ok']) {
            return ['ok' => false, 'error' => $res['error'] ?? 'Erro MP'];
        }

        $preferenceId = (string) ($res['data']['id'] ?? '');
        $initPoint = (string) ($res['data']['init_point'] ?? $res['data']['sandbox_init_point'] ?? '');
        if ($initPoint === '') {
            return ['ok' => false, 'error' => 'Resposta sem init_point do Mercado Pago.'];
        }

        $order->update(['mp_preference_id' => $preferenceId]);

        return ['ok' => true, 'init_point' => $initPoint];
    }

    /**
     * @param  array<string, mixed>  $payment
     * @return array{ok: bool, message: string}
     */
    public function applyPaymentWebhook(array $payment): array
    {
        $ref = (string) ($payment['external_reference'] ?? '');
        if (! str_starts_with($ref, 'shop_order:')) {
            return ['ok' => false, 'message' => 'Não é pagamento de loja.'];
        }

        $orderId = (int) substr($ref, strlen('shop_order:'));
        $order = ShopOrder::query()->with('items')->find($orderId);
        if (! $order) {
            return ['ok' => false, 'message' => 'Pedido de loja não encontrado.'];
        }

        $mpId = isset($payment['id']) ? (string) $payment['id'] : '';
        $status = (string) ($payment['status'] ?? '');
        $amount = isset($payment['transaction_amount']) ? (float) $payment['transaction_amount'] : 0.0;

        if (abs($amount - (float) $order->total) > 0.02) {
            Log::warning('[shop_order] Valor MP diferente do pedido', ['order' => $order->id, 'mp' => $amount, 'expected' => $order->total]);

            return ['ok' => false, 'message' => 'Valor do pagamento não confere com o pedido.'];
        }

        if ($order->mp_payment_id === $mpId && in_array($order->status, [ShopOrder::STATUS_PAID, ShopOrder::STATUS_PREPARING, ShopOrder::STATUS_SHIPPED, ShopOrder::STATUS_DELIVERED], true)) {
            return ['ok' => true, 'message' => 'Pagamento de loja já processado.'];
        }

        return DB::transaction(function () use ($order, $payment, $mpId, $status) {
            $locked = ShopOrder::query()->whereKey($order->id)->lockForUpdate()->first();
            if (! $locked) {
                return ['ok' => false, 'message' => 'Pedido indisponível.'];
            }

            if ($locked->mp_payment_id === $mpId && $locked->status === ShopOrder::STATUS_PAID) {
                return ['ok' => true, 'message' => 'Pagamento de loja já creditado.'];
            }

            $locked->payment_status = $status;
            $locked->mp_payment_id = $mpId ?: $locked->mp_payment_id;

            if ($status === 'approved') {
                if ($locked->status !== ShopOrder::STATUS_PAID) {
                    $this->stock->confirmPayment($locked);
                    $locked->status = ShopOrder::STATUS_PAID;
                    $locked->payment_confirmed_at = now();
                    $locked->save();
                    $this->sendConfirmationMail($locked);
                }

                return ['ok' => true, 'message' => 'Pedido de loja pago.'];
            }

            if (in_array($status, ['rejected', 'cancelled'], true)) {
                if ($locked->status === ShopOrder::STATUS_AWAITING_PAYMENT) {
                    $this->stock->releaseOrder($locked);
                    $locked->status = ShopOrder::STATUS_PAYMENT_FAILED;
                    $locked->save();
                }

                return ['ok' => true, 'message' => 'Pagamento de loja recusado/cancelado.'];
            }

            if (in_array($status, ['pending', 'in_process'], true)) {
                $locked->status = ShopOrder::STATUS_AWAITING_PAYMENT;
                $locked->save();

                return ['ok' => true, 'message' => 'Pagamento de loja pendente.'];
            }

            if ($status === 'expired') {
                if ($locked->status === ShopOrder::STATUS_AWAITING_PAYMENT) {
                    $this->stock->releaseOrder($locked);
                    $locked->status = ShopOrder::STATUS_PAYMENT_EXPIRED;
                    $locked->save();
                }

                return ['ok' => true, 'message' => 'Pagamento de loja expirado.'];
            }

            $locked->save();

            return ['ok' => true, 'message' => 'Status MP '.$status.' registrado.'];
        });
    }

    private function sendConfirmationMail(ShopOrder $order): void
    {
        try {
            Mail::to($order->guest_email)->send(new ShopOrderConfirmationMail($order));
        } catch (\Throwable $e) {
            Log::warning('[shop_order] Falha ao enviar e-mail de acompanhamento: '.$e->getMessage());
        }
    }
}