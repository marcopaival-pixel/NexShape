<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;

class ShopOrder extends Model
{
    public const STATUS_AWAITING_PAYMENT = 'awaiting_payment';

    public const STATUS_PAID = 'paid';

    public const STATUS_PREPARING = 'preparing';

    public const STATUS_SHIPPED = 'shipped';

    public const STATUS_DELIVERED = 'delivered';

    public const STATUS_CANCELLED = 'cancelled';

    public const STATUS_PAYMENT_FAILED = 'payment_failed';

    public const STATUS_PAYMENT_EXPIRED = 'payment_expired';

    protected $fillable = [
        'order_number',
        'user_id',
        'academy_company_id',
        'guest_name',
        'guest_email',
        'guest_phone',
        'guest_document',
        'shipping_address',
        'shop_shipping_method_id',
        'shipping_method_name',
        'shipping_price',
        'shipping_eta_min',
        'shipping_eta_max',
        'subtotal',
        'total',
        'currency',
        'status',
        'payment_status',
        'tracking_code',
        'tracking_token',
        'mp_preference_id',
        'mp_payment_id',
        'payment_confirmed_at',
        'idempotency_key',
        'stock_reserved_at',
    ];

    protected $casts = [
        'shipping_address' => 'array',
        'shipping_price' => 'decimal:2',
        'subtotal' => 'decimal:2',
        'total' => 'decimal:2',
        'payment_confirmed_at' => 'datetime',
        'stock_reserved_at' => 'datetime',
    ];

    public function items(): HasMany
    {
        return $this->hasMany(ShopOrderItem::class);
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    public function isGuest(): bool
    {
        return $this->user_id === null;
    }

    public function statusLabel(): string
    {
        return match ($this->status) {
            self::STATUS_AWAITING_PAYMENT => 'Aguardando pagamento',
            self::STATUS_PAID => 'Pagamento confirmado',
            self::STATUS_PREPARING => 'Em preparação',
            self::STATUS_SHIPPED => 'Enviado',
            self::STATUS_DELIVERED => 'Entregue',
            self::STATUS_CANCELLED => 'Cancelado',
            self::STATUS_PAYMENT_FAILED => 'Pagamento recusado',
            self::STATUS_PAYMENT_EXPIRED => 'Pagamento expirado',
            default => ucfirst(str_replace('_', ' ', (string) $this->status)),
        };
    }
}