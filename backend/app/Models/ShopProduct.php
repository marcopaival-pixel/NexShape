<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Support\Str;

class ShopProduct extends Model
{
    protected $table = 'shop_catalog_products';

    public const CATEGORY_SUPPLEMENTS = 'supplements';

    public const CATEGORY_APPAREL = 'apparel';

    public const CATEGORY_ACCESSORIES = 'accessories';

    public const CATEGORY_EQUIPMENT = 'equipment';

    public const CATEGORY_COURSES = 'courses';

    public const CATEGORY_SERVICES = 'services';

    public const CATEGORY_SLUGS = [
        self::CATEGORY_SUPPLEMENTS,
        self::CATEGORY_APPAREL,
        self::CATEGORY_ACCESSORIES,
        self::CATEGORY_EQUIPMENT,
        self::CATEGORY_COURSES,
        self::CATEGORY_SERVICES,
    ];

    public const CATEGORY_LABELS = [
        self::CATEGORY_SUPPLEMENTS => 'Suplementos e bem-estar',
        self::CATEGORY_APPAREL => 'Roupas e acessorios',
        self::CATEGORY_ACCESSORIES => 'Acessorios',
        self::CATEGORY_EQUIPMENT => 'Equipamentos',
        self::CATEGORY_COURSES => 'Cursos',
        self::CATEGORY_SERVICES => 'Servicos',
    ];

    protected $fillable = [
        'academy_company_id',
        'category',
        'name',
        'slug',
        'description',
        'customization_hint',
        'price',
        'currency',
        'image_url',
        'extra_images',
        'checkout_url',
        'is_active',
        'is_public',
        'track_stock',
        'stock_quantity',
        'stock_reserved',
        'is_made_to_order',
        'production_days_min',
        'production_days_max',
        'sort_order',
    ];

    protected $casts = [
        'price' => 'decimal:2',
        'is_active' => 'boolean',
        'is_public' => 'boolean',
        'track_stock' => 'boolean',
        'is_made_to_order' => 'boolean',
        'extra_images' => 'array',
        'sort_order' => 'integer',
    ];

    protected static function booted(): void
    {
        static::saving(function (self $product) {
            if ($product->slug === null || $product->slug === '') {
                $base = Str::slug($product->name ?: 'produto');
                $slug = $base;
                $i = 1;
                while (self::query()->where('slug', $slug)->where('id', '!=', $product->id ?? 0)->exists()) {
                    $slug = $base.'-'.$i;
                    $i++;
                }
                $product->slug = $slug;
            }
        });
    }

    public function getRouteKeyName(): string
    {
        return 'slug';
    }

    public function academyCompany(): BelongsTo
    {
        return $this->belongsTo(AcademyCompany::class);
    }

    public function variants(): HasMany
    {
        return $this->hasMany(ShopProductVariant::class)->orderBy('sort_order');
    }

  public function activeVariants(): HasMany
    {
        return $this->variants()->where('is_active', true);
    }

    public function scopeCatalog(Builder $query, ?int $companyId): Builder
    {
        return $query
            ->where('is_active', true)
            ->where(function (Builder $inner) use ($companyId) {
                $inner->whereNull('academy_company_id');
                if ($companyId !== null) {
                    $inner->orWhere('academy_company_id', $companyId);
                }
            })
            ->orderBy('sort_order')
            ->orderBy('name');
    }

    public function scopePublicCatalog(Builder $query, ?int $companyId): Builder
    {
        return $query
            ->where('is_active', true)
            ->where('is_public', true)
            ->where(function (Builder $inner) use ($companyId) {
                $inner->whereNull('academy_company_id');
                if ($companyId !== null) {
                    $inner->orWhere('academy_company_id', $companyId);
                }
            })
            ->orderBy('sort_order')
            ->orderBy('name');
    }

    public function availableStock(): int
    {
        return max(0, (int) $this->stock_quantity - (int) $this->stock_reserved);
    }

    public function isPurchasable(?ShopProductVariant $variant = null, int $qty = 1): bool
    {
        if (! $this->is_active || ! $this->is_public) {
            return false;
        }

        if ($this->is_made_to_order && ! $this->track_stock) {
            return true;
        }

        if ($variant !== null) {
            if (! $variant->is_active) {
                return false;
            }
            if ($this->track_stock && $variant->availableStock() < $qty) {
                return false;
            }

            return true;
        }

        if (\Illuminate\Support\Facades\Schema::hasTable('shop_product_variants')
            && $this->activeVariants()->exists()) {
            return false;
        }

        if ($this->track_stock && $this->availableStock() < $qty) {
            return false;
        }

        return $this->price !== null && (float) $this->price > 0;
    }

    public function resolveUnitPrice(?ShopProductVariant $variant = null): float
    {
        if ($variant !== null && $variant->unit_price !== null) {
            return round((float) $variant->unit_price, 2);
        }

        $base = (float) ($this->price ?? 0);
        if ($variant !== null) {
            $base += (float) $variant->price_delta;
        }

        return round($base, 2);
    }

    public function hasActiveVariants(): bool
    {
        if (! \Illuminate\Support\Facades\Schema::hasTable('shop_product_variants')) {
            return false;
        }

        return $this->activeVariants()->exists();
    }
}