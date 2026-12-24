<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Collection;

class ShopShippingMethod extends Model
{
    protected $fillable = [
        'academy_company_id',
        'name',
        'price',
        'estimated_days_min',
        'estimated_days_max',
        'cep_prefixes',
        'is_active',
        'sort_order',
    ];

    protected $casts = [
        'price' => 'decimal:2',
        'cep_prefixes' => 'array',
        'is_active' => 'boolean',
    ];

    public function scopeActiveQuery(Builder $query, ?int $companyId): Builder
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
            ->orderBy('price');
    }

    public static function activeForCep(string $cepDigits, ?int $companyId): Collection
    {
        $prefix = substr($cepDigits, 0, 5);

        return self::query()
            ->activeQuery($companyId)
            ->get()
            ->filter(function (self $method) use ($prefix) {
                $prefixes = $method->cep_prefixes;
                if ($prefixes === null || $prefixes === []) {
                    return true;
                }

                return in_array($prefix, $prefixes, true);
            })
            ->values();
    }

    public function matchesCep(string $cepDigits): bool
    {
        $prefixes = $this->cep_prefixes;
        if ($prefixes === null || $prefixes === []) {
            return true;
        }

        return in_array(substr($cepDigits, 0, 5), $prefixes, true);
    }
}