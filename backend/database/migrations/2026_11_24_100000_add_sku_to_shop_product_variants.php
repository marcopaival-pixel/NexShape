<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (Schema::hasTable('shop_product_variants')) {
            Schema::table('shop_product_variants', function (Blueprint $table) {
                if (! Schema::hasColumn('shop_product_variants', 'sku')) {
                    $table->string('sku', 64)->nullable()->after('shop_product_id');
                }
                if (! Schema::hasColumn('shop_product_variants', 'unit_price')) {
                    $table->decimal('unit_price', 12, 2)->nullable()->after('color');
                }
            });
        }
    }

    public function down(): void
    {
        if (Schema::hasTable('shop_product_variants')) {
            Schema::table('shop_product_variants', function (Blueprint $table) {
                if (Schema::hasColumn('shop_product_variants', 'sku')) {
                    $table->dropColumn('sku');
                }
                if (Schema::hasColumn('shop_product_variants', 'unit_price')) {
                    $table->dropColumn('unit_price');
                }
            });
        }
    }
};
