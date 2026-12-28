<?php

namespace App\Http\Controllers\Admin;

use App\Http\Controllers\Controller;
use App\Models\ShopProduct;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Validation\Rule;
use Illuminate\View\View;

class ShopCatalogAdminController extends Controller
{
    public function index(Request $request): View
    {
        $query = ShopProduct::query()->withCount('variants')->orderBy('sort_order')->orderBy('name');
        if ($request->filled('q')) {
            $q = '%'.$request->string('q').'%';
            $query->where(function ($inner) use ($q) {
                $inner->where('name', 'like', $q)->orWhere('slug', 'like', $q);
            });
        }

        if ($request->filled('public')) {
            $query->where('is_public', $request->boolean('public'));
        }

        $products = $query->paginate(20)->withQueryString();

        return view('admin.shop.products.index', compact('products'));
    }

    public function create(): View
    {
        return view('admin.shop.products.create', [
            'categories' => ShopProduct::CATEGORY_SLUGS,
            'categoryLabels' => ShopProduct::CATEGORY_LABELS,
        ]);
    }

    public function store(Request $request): RedirectResponse
    {
        $data = $this->validateProduct($request);
        $product = ShopProduct::query()->create([
            ...$data,
            'currency' => $data['currency'] ?? 'BRL',
            'sort_order' => (int) ($data['sort_order'] ?? 0),
            'stock_quantity' => (int) ($request->input('stock_quantity', 0)),
            'academy_company_id' => config('projeto.shop_public_company_id'),
            'is_public' => $request->boolean('is_public'),
            'is_active' => $request->boolean('is_active', true),
            'track_stock' => $request->boolean('track_stock', true),
            'is_made_to_order' => $request->boolean('is_made_to_order'),
        ]);

        return redirect()
            ->route('admin.shop.products.edit', ['shopProduct' => $product->id])
            ->with('success', 'Produto criado. Configure variações se necessário.');
    }

    public function edit(ShopProduct $shopProduct): View
    {
        $shopProduct->load(['variants' => fn ($q) => $q->orderBy('sort_order')]);

        return view('admin.shop.products.edit', [
            'product' => $shopProduct,
            'categories' => ShopProduct::CATEGORY_SLUGS,
            'categoryLabels' => ShopProduct::CATEGORY_LABELS,
        ]);
    }

    public function update(Request $request, ShopProduct $shopProduct): RedirectResponse
    {
        $data = $this->validateProduct($request, $shopProduct->id);

        $shopProduct->update([
            ...$data,
            'currency' => $data['currency'] ?? $shopProduct->currency,
            'sort_order' => (int) ($data['sort_order'] ?? $shopProduct->sort_order),
            'stock_quantity' => (int) $request->input('stock_quantity', $shopProduct->stock_quantity),
            'is_public' => $request->boolean('is_public'),
            'is_active' => $request->boolean('is_active', true),
            'track_stock' => $request->boolean('track_stock', true),
            'is_made_to_order' => $request->boolean('is_made_to_order'),
            'production_days_min' => $request->input('production_days_min'),
            'production_days_max' => $request->input('production_days_max'),
        ]);

        return back()->with('success', 'Produto atualizado.');
    }

    /**
     * @return array<string, mixed>
     */
    private function validateProduct(Request $request, ?int $ignoreId = null): array
    {
        return $request->validate([
            'category' => ['required', 'string', Rule::in(ShopProduct::CATEGORY_SLUGS)],
            'name' => ['required', 'string', 'max:190'],
            'slug' => ['nullable', 'string', 'max:190', Rule::unique('shop_catalog_products', 'slug')->ignore($ignoreId)],
            'description' => ['nullable', 'string'],
            'customization_hint' => ['nullable', 'string'],
            'price' => ['required', 'numeric', 'min:0'],
            'currency' => ['nullable', 'string', 'size:3'],
            'image_url' => ['nullable', 'url', 'max:500'],
            'sort_order' => ['nullable', 'integer', 'min:0'],
            'stock_quantity' => ['nullable', 'integer', 'min:0'],
            'production_days_min' => ['nullable', 'integer', 'min:0'],
            'production_days_max' => ['nullable', 'integer', 'min:0'],
        ]);
    }
}