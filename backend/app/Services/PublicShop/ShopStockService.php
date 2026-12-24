<?php

namespace App\Services\PublicShop;

use App\Models\ShopOrder;
use App\Models\ShopOrderItem;
use App\Models\ShopProduct;
use App\Models\ShopProductVariant;
use Illuminate\Support\Facades\DB;
use RuntimeException;

class ShopStockService
{
    /**
     * @param  array<int, array{product: ShopProduct, variant: ?ShopProductVariant, quantity: int}>  $lines
     */
    public function reserveForOrder(array $lines): void
    {
        DB::transaction(function () use ($lines) {
            foreach ($lines as $line) {
                /** @var ShopProduct $product */
                $product = $line['product'];
                $variant = $line['variant'] ?? null;
                $qty = (int) $line['quantity'];

                if ($product->is_made_to_order && ! $product->track_stock) {
                    continue;
                }

                if ($variant !== null && $product->track_stock) {
                    $locked = ShopProductVariant::query()->whereKey($variant->id)->lockForUpdate()->first();
                    if (! $locked || $locked->availableStock() < $qty) {
                        throw new RuntimeException("Estoque insuficiente para {$product->name} ({$locked?->label}).");
                    }
                    $locked->increment('stock_reserved', $qty);
                } elseif ($product->track_stock) {
                    $locked = ShopProduct::query()->whereKey($product->id)->lockForUpdate()->first();
                    if (! $locked || $locked->availableStock() < $qty) {
                        throw new RuntimeException("Estoque insuficiente para {$product->name}.");
                    }
                    $locked->increment('stock_reserved', $qty);
                }
            }
        });
    }

    public function releaseOrder(ShopOrder $order): void
    {
        if ($order->stock_reserved_at === null) {
            return;
        }

        DB::transaction(function () use ($order) {
            foreach ($order->items as $item) {
                $this->releaseItem($item);
            }
            $order->update(['stock_reserved_at' => null]);
        });
    }

    public function confirmPayment(ShopOrder $order): void
    {
        if ($order->stock_reserved_at === null) {
            return;
        }

        DB::transaction(function () use ($order) {
            foreach ($order->items as $item) {
                $this->confirmItem($item);
            }
            $order->update(['stock_reserved_at' => null]);
        });
    }

    private function releaseItem(ShopOrderItem $item): void
    {
        $snapshot = $item->snapshot ?? [];
        if (($snapshot['track_stock'] ?? true) === false) {
            return;
        }

        $qty = (int) $item->quantity;
        if ($item->shop_product_variant_id) {
            ShopProductVariant::query()
                ->whereKey($item->shop_product_variant_id)
                ->decrement('stock_reserved', $qty);
        } elseif ($item->shop_product_id) {
            ShopProduct::query()
                ->whereKey($item->shop_product_id)
                ->decrement('stock_reserved', $qty);
        }
    }

    private function confirmItem(ShopOrderItem $item): void
    {
        $snapshot = $item->snapshot ?? [];
        if (($snapshot['track_stock'] ?? true) === false || ($snapshot['is_made_to_order'] ?? false)) {
            $this->releaseItem($item);

            return;
        }

        $qty = (int) $item->quantity;
        if ($item->shop_product_variant_id) {
            ShopProductVariant::query()->whereKey($item->shop_product_variant_id)->lockForUpdate()->first();
            ShopProductVariant::query()
                ->whereKey($item->shop_product_variant_id)
                ->decrement('stock_reserved', $qty);
            ShopProductVariant::query()
                ->whereKey($item->shop_product_variant_id)
                ->decrement('stock_quantity', $qty);
        } elseif ($item->shop_product_id) {
            ShopProduct::query()->whereKey($item->shop_product_id)->lockForUpdate()->first();
            ShopProduct::query()
                ->whereKey($item->shop_product_id)
                ->decrement('stock_reserved', $qty);
            ShopProduct::query()
                ->whereKey($item->shop_product_id)
                ->decrement('stock_quantity', $qty);
        }
    }
}