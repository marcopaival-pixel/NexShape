<?php

namespace App\Http\Controllers\PublicShop;

use App\Http\Controllers\Controller;
use App\Models\ShopOrder;
use Illuminate\View\View;

class OrderTrackingController extends Controller
{
    public function show(string $trackingToken): View
    {
        $order = ShopOrder::query()
            ->where('tracking_token', $trackingToken)
            ->with('items')
            ->firstOrFail();

        return view('public-shop.order', compact('order'));
    }
}