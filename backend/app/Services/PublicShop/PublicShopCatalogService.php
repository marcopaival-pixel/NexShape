<?php

namespace App\Services\PublicShop;

use App\Models\ShopProduct;
use Illuminate\Contracts\Pagination\LengthAwarePaginator;
use Illuminate\Database\Eloquent\Builder;

class PublicShopCatalogService
{
    public function publicCompanyId(): ?int
    {
        $id = config('projeto.shop_public_company_id');

        return $id !== null && $id !== '' ? (int) $id : null;
    }

    public function baseQuery(): Builder
    {
        return ShopProduct::query()->publicCatalog($this->publicCompanyId());
    }

    public function listProducts(?string $search, ?string $category, int $perPage = 12): LengthAwarePaginator
    {
        $query = $this->baseQuery();

        if ($category !== null && $category !== '') {
            $query->where('category', $category);
        }

        if ($search !== null && trim($search) !== '') {
            $term = '%'.trim($search).'%';
            $query->where(function (Builder $inner) use ($term) {
                $inner->where('name', 'like', $term)
                    ->orWhere('description', 'like', $term);
            });
        }

        return $query->paginate($perPage)->withQueryString();
    }

    public function findPublicBySlug(string $slug): ?ShopProduct
    {
        return $this->baseQuery()
            ->where('slug', $slug)
            ->with(['activeVariants'])
            ->first();
    }
}