<?php

namespace App\Services\PublicShop;

use App\Models\ShopProduct;
use App\Models\ShopProductVariant;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Facades\Session;
use Illuminate\Support\Str;

class PublicShopCartService
{
    public const SESSION_KEY = 'public_shop_cart';

    public function lines(): array
    {
        return Session::get(self::SESSION_KEY, []);
    }

    public function countItems(): int
    {
        return array_sum(array_column($this->lines(), 'quantity'));
    }

    /**
     * @return array{lines: array<int, array<string, mixed>>, subtotal: float, errors: array<int, string>}
     */
    public function resolvedCart(PublicShopCatalogService $catalog): array
    {
        $errors = [];
        $lines = [];
        $subtotal = 0.0;

        foreach ($this->lines() as $line) {
            $product = ShopProduct::query()
                ->publicCatalog($catalog->publicCompanyId())
                ->where('id', $line['product_id'] ?? 0)
                ->first();

            if (! $product) {
                $errors[] = 'Um item do carrinho não está mais disponível.';
                continue;
            }

            $variant = null;
            if (! empty($line['variant_id'])) {
                $variant = ShopProductVariant::query()
                    ->where('shop_product_id', $product->id)
                    ->where('id', $line['variant_id'])
                    ->where('is_active', true)
                    ->first();
                if (! $variant) {
                    $errors[] = "Variação indisponível para {$product->name}.";
                    continue;
                }
            }

            $qty = max(1, (int) ($line['quantity'] ?? 1));
            if (! $product->isPurchasable($variant, $qty)) {
                $errors[] = "{$product->name} está indisponível na quantidade solicitada.";
                continue;
            }

            $unit = $product->resolveUnitPrice($variant);
            $lineTotal = round($unit * $qty, 2);
            $subtotal += $lineTotal;

            $lines[] = [
                'line_key' => $line['line_key'],
                'product' => $product,
                'variant' => $variant,
                'quantity' => $qty,
                'unit_price' => $unit,
                'line_total' => $lineTotal,
                'customization_notes' => $line['customization_notes'] ?? null,
            ];
        }

        return ['lines' => $lines, 'subtotal' => round($subtotal, 2), 'errors' => $errors];
    }

    public function add(int $productId, ?int $variantId, int $quantity, ?string $customizationNotes): array
    {
        $catalog = app(PublicShopCatalogService::class);
        $product = ShopProduct::query()
            ->publicCatalog($catalog->publicCompanyId())
            ->where('id', $productId)
            ->first();

        if (! $product) {
            return ['ok' => false, 'message' => 'Produto não encontrado na loja.'];
        }

        $variant = null;
        if ($variantId) {
            $variant = $product->activeVariants()->where('id', $variantId)->first();
            if (! $variant) {
                return ['ok' => false, 'message' => 'Variação inválida.'];
            }
        } elseif ($this->productHasActiveVariants($product)) {
            return ['ok' => false, 'message' => 'Selecione tamanho ou cor antes de adicionar.'];
        }

        $qty = max(1, min(99, $quantity));
        if ($variant !== null) {
            if (! $variant->isPurchasable($product, $qty)) {
                return ['ok' => false, 'message' => 'Variação indisponível no momento.'];
            }
        } elseif (! $product->isPurchasable(null, $qty)) {
            return ['ok' => false, 'message' => 'Produto indisponível no momento.'];
        }

        $lines = $this->lines();
        $merged = false;
        foreach ($lines as &$line) {
            if ((int) $line['product_id'] === $productId
                && (int) ($line['variant_id'] ?? 0) === (int) ($variantId ?? 0)
                && (string) ($line['customization_notes'] ?? '') === (string) ($customizationNotes ?? '')
            ) {
                $line['quantity'] = min(99, (int) $line['quantity'] + $qty);
                $merged = true;
                break;
            }
        }
        unset($line);

        if (! $merged) {
            $lines[] = [
                'line_key' => Str::uuid()->toString(),
                'product_id' => $productId,
                'variant_id' => $variantId,
                'quantity' => $qty,
                'customization_notes' => $customizationNotes,
            ];
        }

        Session::put(self::SESSION_KEY, $lines);

        return ['ok' => true, 'message' => 'Item adicionado ao carrinho.'];
    }

    public function updateQuantity(string $lineKey, int $quantity): void
    {
        $lines = $this->lines();
        foreach ($lines as &$line) {
            if ($line['line_key'] === $lineKey) {
                $line['quantity'] = max(1, min(99, $quantity));
                break;
            }
        }
        unset($line);
        Session::put(self::SESSION_KEY, $lines);
    }

    public function remove(string $lineKey): void
    {
        $lines = array_values(array_filter($this->lines(), fn ($l) => $l['line_key'] !== $lineKey));
        Session::put(self::SESSION_KEY, $lines);
    }

    public function clear(): void
    {
        Session::forget(self::SESSION_KEY);
    }

    private function productHasActiveVariants(ShopProduct $product): bool
    {
        if (! Schema::hasTable('shop_product_variants')) {
            return false;
        }

        return $product->activeVariants()->exists();
    }
}