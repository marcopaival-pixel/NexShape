<?php

namespace App\Services\PublicShop;

use App\Models\ShopOrder;
use App\Models\ShopOrderItem;
use App\Models\ShopShippingMethod;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use RuntimeException;

class ShopCheckoutService
{
    public function __construct(
        private readonly PublicShopCartService $cart,
        private readonly PublicShopCatalogService $catalog,
        private readonly ShopStockService $stock,
        private readonly ShopOrderPaymentService $payments,
    ) {}

    public function normalizeCep(string $cep): ?string
    {
        $digits = preg_replace('/\D/', '', $cep);
        if ($digits === null || strlen($digits) !== 8) {
            return null;
        }

        return $digits;
    }

    /**
     * @param  array<string, mixed>  $input
     * @return array{ok: bool, message?: string, order?: ShopOrder, init_point?: string}
     */
    public function checkout(array $input, ?int $userId = null): array
    {
        $resolved = $this->cart->resolvedCart($this->catalog);
        if ($resolved['lines'] === []) {
            return ['ok' => false, 'message' => 'Seu carrinho está vazio.'];
        }
        if ($resolved['errors'] !== []) {
            return ['ok' => false, 'message' => implode(' ', $resolved['errors'])];
        }

        $cep = $this->normalizeCep((string) ($input['cep'] ?? ''));
        if ($cep === null) {
            return ['ok' => false, 'message' => 'CEP inválido. Informe 8 dígitos.'];
        }

        $shippingMethodId = (int) ($input['shipping_method_id'] ?? 0);
        $method = ShopShippingMethod::query()->find($shippingMethodId);
        if (! $method || ! $method->is_active || ! $method->matchesCep($cep)) {
            return ['ok' => false, 'message' => 'Modalidade de entrega inválida para este CEP.'];
        }

        $companyId = $this->catalog->publicCompanyId();
        if ($method->academy_company_id !== null && $companyId !== null
            && (int) $method->academy_company_id !== $companyId) {
            return ['ok' => false, 'message' => 'Frete não disponível para esta operação.'];
        }

        $subtotal = $resolved['subtotal'];
        $shippingPrice = round((float) $method->price, 2);
        $total = round($subtotal + $shippingPrice, 2);

        $idempotency = (string) ($input['idempotency_key'] ?? Str::uuid());
        $existing = ShopOrder::query()
            ->where('idempotency_key', $idempotency)
            ->whereIn('status', [ShopOrder::STATUS_AWAITING_PAYMENT, ShopOrder::STATUS_PAID])
            ->first();
        if ($existing) {
            if ($existing->mp_preference_id && $existing->status === ShopOrder::STATUS_AWAITING_PAYMENT) {
                $init = $this->payments->createPreferenceForOrder($existing);

                return $init['ok']
                    ? ['ok' => true, 'order' => $existing, 'init_point' => $init['init_point']]
                    : ['ok' => false, 'message' => $init['error'] ?? 'Não foi possível retomar o pagamento.'];
            }
        }

        try {
            $order = DB::transaction(function () use ($input, $resolved, $method, $cep, $subtotal, $shippingPrice, $total, $userId, $companyId, $idempotency) {
                $this->stock->reserveForOrder($resolved['lines']);

                $order = ShopOrder::query()->create([
                    'order_number' => 'NS'.now()->format('ymd').strtoupper(Str::random(6)),
                    'user_id' => $userId,
                    'academy_company_id' => $companyId,
                    'guest_name' => (string) $input['name'],
                    'guest_email' => (string) $input['email'],
                    'guest_phone' => $input['phone'] ?? null,
                    'guest_document' => $input['document'] ?? null,
                    'shipping_address' => [
                        'cep' => $cep,
                        'street' => (string) $input['street'],
                        'number' => (string) $input['number'],
                        'complement' => $input['complement'] ?? null,
                        'district' => (string) $input['district'],
                        'city' => (string) $input['city'],
                        'state' => strtoupper((string) $input['state']),
                    ],
                    'shop_shipping_method_id' => $method->id,
                    'shipping_method_name' => $method->name,
                    'shipping_price' => $shippingPrice,
                    'shipping_eta_min' => $method->estimated_days_min,
                    'shipping_eta_max' => $method->estimated_days_max,
                    'subtotal' => $subtotal,
                    'total' => $total,
                    'currency' => 'BRL',
                    'status' => ShopOrder::STATUS_AWAITING_PAYMENT,
                    'tracking_token' => Str::random(48),
                    'idempotency_key' => $idempotency,
                    'stock_reserved_at' => now(),
                ]);

                foreach ($resolved['lines'] as $line) {
                    $product = $line['product'];
                    $variant = $line['variant'] ?? null;
                    ShopOrderItem::query()->create([
                        'shop_order_id' => $order->id,
                        'shop_product_id' => $product->id,
                        'shop_product_variant_id' => $variant?->id,
                        'product_name' => $product->name,
                        'variant_label' => $variant?->label,
                        'unit_price' => $line['unit_price'],
                        'quantity' => $line['quantity'],
                        'line_total' => $line['line_total'],
                        'customization_notes' => $line['customization_notes'] ?? null,
                        'snapshot' => [
                            'slug' => $product->slug,
                            'sku' => $variant?->sku,
                            'variant_id' => $variant?->id,
                            'image_url' => $product->image_url,
                            'category' => $product->category,
                            'track_stock' => $product->track_stock,
                            'is_made_to_order' => $product->is_made_to_order,
                            'production_days_min' => $product->production_days_min,
                            'production_days_max' => $product->production_days_max,
                        ],
                    ]);
                }

                return $order;
            });
        } catch (RuntimeException $e) {
            return ['ok' => false, 'message' => $e->getMessage()];
        }

        $preference = $this->payments->createPreferenceForOrder($order);
        if (! $preference['ok']) {
            $this->stock->releaseOrder($order);
            $order->update(['status' => ShopOrder::STATUS_CANCELLED]);

            return ['ok' => false, 'message' => $preference['error'] ?? 'Mercado Pago indisponível. Configure MP_ACCESS_TOKEN.'];
        }

        $this->cart->clear();

        return [
            'ok' => true,
            'order' => $order->fresh('items'),
            'init_point' => $preference['init_point'],
        ];
    }
}