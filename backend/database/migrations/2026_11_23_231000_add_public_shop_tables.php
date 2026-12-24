<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (Schema::hasTable('shop_catalog_products')) {
            Schema::table('shop_catalog_products', function (Blueprint $table) {
                if (! Schema::hasColumn('shop_catalog_products', 'slug')) {
                    $table->string('slug')->nullable()->after('name');
                }
                if (! Schema::hasColumn('shop_catalog_products', 'is_public')) {
                    $table->boolean('is_public')->default(false)->after('is_active');
                }
                if (! Schema::hasColumn('shop_catalog_products', 'track_stock')) {
                    $table->boolean('track_stock')->default(true)->after('is_public');
                }
                if (! Schema::hasColumn('shop_catalog_products', 'stock_quantity')) {
                    $table->unsignedInteger('stock_quantity')->default(0)->after('track_stock');
                }
                if (! Schema::hasColumn('shop_catalog_products', 'stock_reserved')) {
                    $table->unsignedInteger('stock_reserved')->default(0)->after('stock_quantity');
                }
                if (! Schema::hasColumn('shop_catalog_products', 'is_made_to_order')) {
                    $table->boolean('is_made_to_order')->default(false)->after('stock_reserved');
                }
                if (! Schema::hasColumn('shop_catalog_products', 'production_days_min')) {
                    $table->unsignedSmallInteger('production_days_min')->nullable()->after('is_made_to_order');
                }
                if (! Schema::hasColumn('shop_catalog_products', 'production_days_max')) {
                    $table->unsignedSmallInteger('production_days_max')->nullable()->after('production_days_min');
                }
                if (! Schema::hasColumn('shop_catalog_products', 'extra_images')) {
                    $table->json('extra_images')->nullable()->after('image_url');
                }
                if (! Schema::hasColumn('shop_catalog_products', 'customization_hint')) {
                    $table->text('customization_hint')->nullable()->after('description');
                }
            });
        }

        if (! Schema::hasTable('shop_product_variants')) {
            Schema::create('shop_product_variants', function (Blueprint $table) {
                $table->id();
                $table->foreignId('shop_product_id')->constrained('shop_catalog_products')->cascadeOnDelete();
                $table->string('label');
                $table->string('size', 32)->nullable();
                $table->string('color', 64)->nullable();
                $table->decimal('price_delta', 12, 2)->default(0);
                $table->unsignedInteger('stock_quantity')->default(0);
                $table->unsignedInteger('stock_reserved')->default(0);
                $table->boolean('is_active')->default(true);
                $table->unsignedSmallInteger('sort_order')->default(0);
                $table->timestamps();

                $table->index(['shop_product_id', 'is_active']);
            });
        }

        if (! Schema::hasTable('shop_shipping_methods')) {
            Schema::create('shop_shipping_methods', function (Blueprint $table) {
                $table->id();
                $table->unsignedBigInteger('academy_company_id')->nullable();
                $table->string('name');
                $table->decimal('price', 12, 2);
                $table->unsignedSmallInteger('estimated_days_min')->default(3);
                $table->unsignedSmallInteger('estimated_days_max')->default(10);
                $table->json('cep_prefixes')->nullable();
                $table->boolean('is_active')->default(true);
                $table->unsignedSmallInteger('sort_order')->default(0);
                $table->timestamps();
            });
        }

        if (! Schema::hasTable('shop_orders')) {
            Schema::create('shop_orders', function (Blueprint $table) {
                $table->id();
                $table->string('order_number', 32)->unique();
                $table->unsignedBigInteger('user_id')->nullable();
                $table->unsignedBigInteger('academy_company_id')->nullable();
                $table->string('guest_name');
                $table->string('guest_email');
                $table->string('guest_phone', 20)->nullable();
                $table->string('guest_document', 20)->nullable();
                $table->json('shipping_address');
                $table->unsignedBigInteger('shop_shipping_method_id')->nullable();
                $table->string('shipping_method_name')->nullable();
                $table->decimal('shipping_price', 12, 2)->default(0);
                $table->unsignedSmallInteger('shipping_eta_min')->nullable();
                $table->unsignedSmallInteger('shipping_eta_max')->nullable();
                $table->decimal('subtotal', 12, 2);
                $table->decimal('total', 12, 2);
                $table->string('currency', 3)->default('BRL');
                $table->string('status', 32)->default('awaiting_payment');
                $table->string('payment_status', 32)->nullable();
                $table->string('tracking_code', 64)->nullable();
                $table->string('tracking_token', 64)->unique();
                $table->string('mp_preference_id')->nullable();
                $table->string('mp_payment_id')->nullable()->unique();
                $table->timestamp('payment_confirmed_at')->nullable();
                $table->string('idempotency_key', 64)->nullable()->unique();
                $table->timestamp('stock_reserved_at')->nullable();
                $table->timestamps();

                $table->index(['status', 'created_at']);
            });
        }

        if (! Schema::hasTable('shop_order_items')) {
            Schema::create('shop_order_items', function (Blueprint $table) {
                $table->id();
                $table->foreignId('shop_order_id')->constrained('shop_orders')->cascadeOnDelete();
                $table->unsignedBigInteger('shop_product_id')->nullable();
                $table->unsignedBigInteger('shop_product_variant_id')->nullable();
                $table->string('product_name');
                $table->string('variant_label')->nullable();
                $table->decimal('unit_price', 12, 2);
                $table->unsignedInteger('quantity');
                $table->decimal('line_total', 12, 2);
                $table->text('customization_notes')->nullable();
                $table->json('snapshot')->nullable();
                $table->timestamps();
            });
        }
    }

    public function down(): void
    {
        Schema::dropIfExists('shop_order_items');
        Schema::dropIfExists('shop_orders');
        Schema::dropIfExists('shop_shipping_methods');
        Schema::dropIfExists('shop_product_variants');

        if (Schema::hasTable('shop_catalog_products')) {
            Schema::table('shop_catalog_products', function (Blueprint $table) {
                foreach ([
                    'slug', 'is_public', 'track_stock', 'stock_quantity', 'stock_reserved',
                    'is_made_to_order', 'production_days_min', 'production_days_max',
                    'extra_images', 'customization_hint',
                ] as $col) {
                    if (Schema::hasColumn('shop_catalog_products', $col)) {
                        $table->dropColumn($col);
                    }
                }
            });
        }
    }
};