<?php

namespace App\Http\Controllers\PublicShop;

use App\Http\Controllers\Controller;
use App\Models\ShopProduct;
use App\Services\PublicShop\PublicShopCatalogService;
use Illuminate\Http\Request;
use Illuminate\View\View;

class StorefrontController extends Controller
{
    public function index(Request $request, PublicShopCatalogService $catalog): View
    {
        $search = $request->string('q')->toString();
        $category = $request->string('category')->toString() ?: null;
        if ($category !== null && ! in_array($category, ShopProduct::CATEGORY_SLUGS, true)) {
            $category = null;
        }

        $products = $catalog->listProducts($search, $category);

        return view('public-shop.index', [
            'products' => $products,
            'search' => $search,
            'category' => $category,
            'categories' => ShopProduct::CATEGORY_SLUGS,
            'categoryLabels' => ShopProduct::CATEGORY_LABELS,
        ]);
    }

    public function show(ShopProduct $shopProduct, PublicShopCatalogService $catalog): View
    {
        $product = $catalog->findPublicBySlug($shopProduct->slug);
        abort_unless($product && (int) $product->id === (int) $shopProduct->id, 404);

        return view('public-shop.product', compact('product'));
    }
}