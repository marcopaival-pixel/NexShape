<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\ShopProduct;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Validation\Rule;

class ShopController extends Controller
{
    public function categories(): JsonResponse
    {
        $categories = collect(ShopProduct::CATEGORY_SLUGS)->map(fn (string $slug) => [
            'slug' => $slug,
            'label' => ShopProduct::CATEGORY_LABELS[$slug] ?? $slug,
        ])->values();

        return response()->json([
            'data' => [
                'categories' => $categories,
            ],
        ]);
    }

    public function index(Request $request): JsonResponse
    {
        $validated = $request->validate([
            'category' => ['nullable', 'string', Rule::in(ShopProduct::CATEGORY_SLUGS)],
        ]);

        $user = $request->user();
        $companyId = $user->academy_company_id;

        $query = ShopProduct::query()->catalog($companyId);

        if (! empty($validated['category'])) {
            $query->where('category', $validated['category']);
        }

        $products = $query->get()->map(fn (ShopProduct $product) => $this->productPayload($product));

        return response()->json([
            'data' => [
                'products' => $products,
            ],
        ]);
    }

    public function show(Request $request, ShopProduct $shopProduct): JsonResponse
    {
        $user = $request->user();
        $companyId = $user->academy_company_id;

        if (! $shopProduct->is_active) {
            return response()->json(['message' => 'Produto indisponivel.'], 404);
        }

        if ($shopProduct->academy_company_id !== null
            && (int) $shopProduct->academy_company_id !== (int) $companyId) {
            return response()->json(['message' => 'Produto nao encontrado.'], 404);
        }

        return response()->json([
            'data' => [
                'product' => $this->productPayload($shopProduct),
            ],
        ]);
    }

    private function productPayload(ShopProduct $product): array
    {
        return [
            'id' => $product->id,
            'category' => $product->category,
            'category_label' => ShopProduct::CATEGORY_LABELS[$product->category] ?? $product->category,
            'name' => $product->name,
            'description' => $product->description,
            'price' => $product->price !== null ? (float) $product->price : null,
            'currency' => $product->currency,
            'image_url' => $product->image_url,
            'checkout_url' => $product->checkout_url,
            'is_global' => $product->academy_company_id === null,
        ];
    }
}
