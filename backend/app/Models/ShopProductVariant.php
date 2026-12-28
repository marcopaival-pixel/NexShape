<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class ShopProductVariant extends Model
{
    protected $fillable = [
        'shop_product_id',
        'sku',
        'label',
        'size',
        'color',
        'unit_price',
        'price_delta',
        'stock_quantity',
        'stock_reserved',
        'is_active',
        'sort_order',
    ];

    protected $casts = [
        'unit_price' => 'decimal:2',
        'price_delta' => 'decimal:2',
        'is_active' => 'boolean',
    ];

    public function product(): BelongsTo
    {
        return $this->belongsTo(ShopProduct::class, 'shop_product_id');
    }

    public function availableStock(): int
    {
        return max(0, (int) $this->stock_quantity - (int) $this->stock_reserved);
    }

    public function isPurchasable(ShopProduct $product, int $qty = 1): bool
    {
        if (! $this->is_active || ! $product->is_active || ! $product->is_public) {
            return false;
        }

        if ($product->is_made_to_order && ! $product->track_stock) {
            return true;
        }

        if ($product->track_stock && $this->availableStock() < $qty) {
            return false;
        }

        return true;
    }

    public function resolveUnitPrice(ShopProduct $product): float
    {
        if ($this->unit_price !== null) {
            return round((float) $this->unit_price, 2);
        }

        return $product->resolveUnitPrice($this);
    }
}