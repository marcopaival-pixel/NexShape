<?php

namespace Tests\Feature;

use App\Models\ShopProduct;
use App\Models\User;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class ShopApiTest extends TestCase
{
    protected function setUp(): void
    {
        parent::setUp();

        Schema::dropIfExists('shop_catalog_products');
        Schema::dropIfExists('users');

        Schema::create('users', function (Blueprint $table) {
            $table->increments('id');
            $table->string('email')->unique();
            $table->string('password_hash')->nullable();
            $table->string('name')->nullable();
            $table->unsignedBigInteger('academy_company_id')->nullable();
            $table->boolean('is_admin')->default(false);
            $table->boolean('is_premium')->default(false);
            $table->timestamps();
        });

        Schema::create('shop_catalog_products', function (Blueprint $table) {
            $table->id();
            $table->unsignedBigInteger('academy_company_id')->nullable();
            $table->string('category', 32);
            $table->string('name');
            $table->string('slug')->nullable();
            $table->text('description')->nullable();
            $table->text('customization_hint')->nullable();
            $table->decimal('price', 12, 2)->nullable();
            $table->string('currency', 3)->default('BRL');
            $table->string('image_url')->nullable();
            $table->json('extra_images')->nullable();
            $table->string('checkout_url')->nullable();
            $table->boolean('is_active')->default(true);
            $table->boolean('is_public')->default(false);
            $table->boolean('track_stock')->default(true);
            $table->unsignedInteger('stock_quantity')->default(0);
            $table->unsignedInteger('stock_reserved')->default(0);
            $table->boolean('is_made_to_order')->default(false);
            $table->unsignedSmallInteger('production_days_min')->nullable();
            $table->unsignedSmallInteger('production_days_max')->nullable();
            $table->unsignedSmallInteger('sort_order')->default(0);
            $table->timestamps();
        });
    }

    public function test_shop_categories_requires_auth(): void
    {
        $this->getJson('/api/v1/shop/categories')->assertStatus(401);
    }

    public function test_shop_lists_global_products(): void
    {
        $user = new User();
        $user->id = 1;
        $user->email = 'shop@test.nexshape';
        $user->name = 'Shop Tester';
        $user->academy_company_id = null;
        $user->exists = true;

        Sanctum::actingAs($user);

        ShopProduct::query()->create([
            'category' => ShopProduct::CATEGORY_SUPPLEMENTS,
            'name' => 'Creatina',
            'price' => 79.9,
            'currency' => 'BRL',
            'is_active' => true,
        ]);

        $response = $this->getJson('/api/v1/shop/products?category=supplements');
        $response->assertOk();
        $response->assertJsonPath('data.products.0.name', 'Creatina');
    }
}