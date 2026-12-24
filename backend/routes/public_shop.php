<?php

use App\Http\Controllers\PublicShop\CartController;
use App\Http\Controllers\PublicShop\CheckoutController;
use App\Http\Controllers\PublicShop\OrderTrackingController;
use App\Http\Controllers\PublicShop\StorefrontController;
use Illuminate\Support\Facades\Route;

Route::prefix('loja')->name('public-shop.')->group(function () {
    Route::get('/', [StorefrontController::class, 'index'])->name('index');
    Route::get('/produto/{shopProduct:slug}', [StorefrontController::class, 'show'])->name('product.show');

    Route::get('/carrinho', [CartController::class, 'show'])->name('cart.show');
    Route::post('/carrinho/adicionar', [CartController::class, 'add'])->middleware('throttle:60,1')->name('cart.add');
    Route::patch('/carrinho/{lineKey}', [CartController::class, 'update'])->middleware('throttle:60,1')->name('cart.update');
    Route::delete('/carrinho/{lineKey}', [CartController::class, 'remove'])->middleware('throttle:60,1')->name('cart.remove');

    Route::get('/checkout', [CheckoutController::class, 'show'])->name('checkout.show');
    Route::post('/checkout/frete', [CheckoutController::class, 'quoteShipping'])->middleware('throttle:30,1')->name('checkout.shipping');
    Route::post('/checkout', [CheckoutController::class, 'process'])->middleware('throttle:10,1')->name('checkout.process');
    Route::get('/pedido/{trackingToken}', [OrderTrackingController::class, 'show'])->name('order.track');
});