<?php

namespace Tests\Feature;

use App\Models\ShopOrder;
use App\Models\ShopProduct;
use App\Models\ShopProductVariant;
use App\Models\ShopShippingMethod;
use App\Services\PublicShop\PublicShopCartService;
use App\Services\PublicShop\ShopOrderPaymentService;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;
use Tests\TestCase;

class PublicShopStoreTest extends TestCase
{
    protected function setUp(): void
    {
        parent::setUp();

        Schema::dropIfExists('shop_order_items');
        Schema::dropIfExists('shop_orders');
        Schema::dropIfExists('shop_shipping_methods');
        Schema::dropIfExists('shop_product_variants');
        Schema::dropIfExists('shop_catalog_products');

        Schema::create('shop_product_variants', function (Blueprint $table) {
            $table->id();
            $table->unsignedBigInteger('shop_product_id');
            $table->string('sku', 64)->nullable();
            $table->string('label');
            $table->string('size', 32)->nullable();
            $table->string('color', 64)->nullable();
            $table->decimal('unit_price', 12, 2)->nullable();
            $table->boolean('is_active')->default(true);
            $table->unsignedSmallInteger('sort_order')->default(0);
            $table->decimal('price_delta', 12, 2)->default(0);
            $table->unsignedInteger('stock_quantity')->default(0);
            $table->unsignedInteger('stock_reserved')->default(0);
            $table->timestamps();
        });

        Schema::create('shop_catalog_products', function (Blueprint $table) {
            $table->id();
            $table->unsignedBigInteger('academy_company_id')->nullable();
            $table->string('category', 32);
            $table->string('name');
            $table->string('slug')->nullable();
            $table->text('description')->nullable();
            $table->decimal('price', 12, 2)->nullable();
            $table->string('currency', 3)->default('BRL');
            $table->string('image_url')->nullable();
            $table->boolean('is_active')->default(true);
            $table->boolean('is_public')->default(false);
            $table->boolean('track_stock')->default(true);
            $table->unsignedInteger('stock_quantity')->default(0);
            $table->unsignedInteger('stock_reserved')->default(0);
            $table->boolean('is_made_to_order')->default(false);
            $table->timestamps();
        });

        Schema::create('shop_shipping_methods', function (Blueprint $table) {
            $table->id();
            $table->string('name');
            $table->decimal('price', 12, 2);
            $table->unsignedSmallInteger('estimated_days_min')->default(3);
            $table->unsignedSmallInteger('estimated_days_max')->default(10);
            $table->json('cep_prefixes')->nullable();
            $table->boolean('is_active')->default(true);
            $table->unsignedSmallInteger('sort_order')->default(0);
            $table->timestamps();
        });

        Schema::create('shop_orders', function (Blueprint $table) {
            $table->id();
            $table->string('order_number', 32)->unique();
            $table->unsignedBigInteger('user_id')->nullable();
            $table->string('guest_name');
            $table->string('guest_email');
            $table->json('shipping_address');
            $table->decimal('subtotal', 12, 2);
            $table->decimal('total', 12, 2);
            $table->string('status', 32);
            $table->string('payment_status', 32)->nullable();
            $table->string('tracking_token', 64)->unique();
            $table->string('mp_payment_id')->nullable()->unique();
            $table->timestamp('payment_confirmed_at')->nullable();
            $table->timestamp('stock_reserved_at')->nullable();
            $table->decimal('shipping_price', 12, 2)->default(0);
            $table->timestamps();
        });

        Schema::create('shop_order_items', function (Blueprint $table) {
            $table->id();
            $table->foreignId('shop_order_id');
            $table->string('product_name');
            $table->decimal('unit_price', 12, 2);
            $table->unsignedInteger('quantity');
            $table->decimal('line_total', 12, 2);
            $table->json('snapshot')->nullable();
            $table->timestamps();
        });
    }

    public function test_loja_is_public_without_auth(): void
    {
        $this->get(route('public-shop.index'))->assertOk();
    }

    public function test_unpublished_product_not_in_storefront(): void
    {
        $hidden = ShopProduct::query()->create([
            'category' => ShopProduct::CATEGORY_APPAREL,
            'name' => 'Camiseta secreta',
            'slug' => 'camiseta-secreta',
            'price' => 99,
            'is_active' => true,
            'is_public' => false,
        ]);

        $this->get(route('public-shop.product.show', $hidden))->assertNotFound();
    }

    public function test_guest_can_add_public_product_to_cart(): void
    {
        $product = ShopProduct::query()->create([
            'category' => ShopProduct::CATEGORY_SUPPLEMENTS,
            'name' => 'Whey Public',
            'slug' => 'whey-public',
            'price' => 120,
            'is_active' => true,
            'is_public' => true,
            'stock_quantity' => 10,
            'track_stock' => true,
        ]);

        $this->post(route('public-shop.cart.add'), [
            'product_id' => $product->id,
            'quantity' => 1,
        ])->assertRedirect(route('public-shop.cart.show'));

        $cart = app(PublicShopCartService::class);
        $this->assertSame(1, $cart->countItems());
    }

    public function test_duplicate_shop_webhook_is_idempotent(): void
    {
        $order = ShopOrder::query()->create([
            'order_number' => 'NS-TEST-1',
            'guest_name' => 'Test',
            'guest_email' => 'guest@test.nexshape',
            'shipping_address' => ['cep' => '01310100'],
            'subtotal' => 100,
            'total' => 100,
            'status' => ShopOrder::STATUS_AWAITING_PAYMENT,
            'tracking_token' => str_repeat('a', 48),
            'stock_reserved_at' => now(),
        ]);

        $payment = [
            'id' => 'pay-shop-1',
            'status' => 'approved',
            'external_reference' => 'shop_order:'.$order->id,
            'transaction_amount' => 100.0,
        ];

        $svc = app(ShopOrderPaymentService::class);
        $first = $svc->applyPaymentWebhook($payment);
        $second = $svc->applyPaymentWebhook($payment);

        $this->assertTrue($first['ok']);
        $this->assertTrue($second['ok']);
        $this->assertSame(ShopOrder::STATUS_PAID, $order->fresh()->status);
    }

    public function test_shipping_requires_valid_cep(): void
    {
        ShopShippingMethod::query()->create([
            'name' => 'PAC',
            'price' => 25,
            'estimated_days_min' => 3,
            'estimated_days_max' => 8,
            'is_active' => true,
        ]);

        $this->postJson(route('public-shop.checkout.shipping'), ['cep' => 'abc'])
            ->assertStatus(422);
    }

    public function test_storefront_lists_only_published_products(): void
    {
        ShopProduct::query()->create([
            'category' => ShopProduct::CATEGORY_APPAREL,
            'name' => 'Visivel',
            'slug' => 'visivel',
            'price' => 10,
            'is_active' => true,
            'is_public' => true,
            'stock_quantity' => 2,
        ]);
        ShopProduct::query()->create([
            'category' => ShopProduct::CATEGORY_APPAREL,
            'name' => 'NaoVisivel',
            'slug' => 'nao-visivel',
            'price' => 10,
            'is_active' => true,
            'is_public' => false,
            'stock_quantity' => 2,
        ]);

        $this->get(route('public-shop.index'))->assertOk()->assertSee('Visivel')->assertDontSee('NaoVisivel');
    }

    public function test_out_of_stock_variant_rejected(): void
    {
        $product = ShopProduct::query()->create([
            'category' => ShopProduct::CATEGORY_APPAREL,
            'name' => 'Com variantes',
            'slug' => 'com-variantes',
            'price' => 50,
            'is_public' => true,
            'track_stock' => true,
        ]);

        $ok = ShopProductVariant::query()->create([
            'shop_product_id' => $product->id,
            'sku' => 'OK-1',
            'label' => 'M',
            'unit_price' => 50,
            'stock_quantity' => 5,
            'is_active' => true,
        ]);

        $soldOut = ShopProductVariant::query()->create([
            'shop_product_id' => $product->id,
            'sku' => 'OUT-1',
            'label' => 'G',
            'unit_price' => 50,
            'stock_quantity' => 0,
            'is_active' => true,
        ]);

        $this->post(route('public-shop.cart.add'), [
            'product_id' => $product->id,
            'variant_id' => $soldOut->id,
            'quantity' => 1,
        ])->assertRedirect()->assertSessionHas('error');

        $this->post(route('public-shop.cart.add'), [
            'product_id' => $product->id,
            'variant_id' => $ok->id,
            'quantity' => 1,
        ])->assertRedirect(route('public-shop.cart.show'));
    }

    public function test_deactivated_variant_stays_in_database(): void
    {
        $product = ShopProduct::query()->create([
            'category' => ShopProduct::CATEGORY_APPAREL,
            'name' => 'P',
            'slug' => 'p',
            'price' => 1,
            'is_public' => true,
        ]);

        $variant = ShopProductVariant::query()->create([
            'shop_product_id' => $product->id,
            'label' => 'Unica',
            'stock_quantity' => 1,
            'is_active' => true,
        ]);

        $variant->update(['is_active' => false]);
        $this->assertDatabaseHas('shop_product_variants', ['id' => $variant->id, 'is_active' => 0]);
    }

    public function test_tampered_checkout_price_rejected_on_webhook(): void
    {
        $order = ShopOrder::query()->create([
            'order_number' => 'NS-TEST-2',
            'guest_name' => 'Test',
            'guest_email' => 'guest2@test.nexshape',
            'shipping_address' => ['cep' => '01310100'],
            'subtotal' => 50,
            'total' => 50,
            'status' => ShopOrder::STATUS_AWAITING_PAYMENT,
            'tracking_token' => str_repeat('b', 48),
        ]);

        $result = app(ShopOrderPaymentService::class)->applyPaymentWebhook([
            'id' => 'pay-shop-2',
            'status' => 'approved',
            'external_reference' => 'shop_order:'.$order->id,
            'transaction_amount' => 10.0,
        ]);

        $this->assertFalse($result['ok']);
        $this->assertSame(ShopOrder::STATUS_AWAITING_PAYMENT, $order->fresh()->status);
    }
}