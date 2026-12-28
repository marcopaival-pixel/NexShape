<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
  public function up(): void
    {
        if (Schema::hasTable('shop_catalog_products')) {
            return;
        }

        Schema::create('shop_catalog_products', function (Blueprint $table) {
            $table->id();
            $table->foreignId('academy_company_id')->nullable()->constrained('academy_companies')->nullOnDelete();
            $table->string('category', 32);
            $table->string('name');
            $table->text('description')->nullable();
            $table->decimal('price', 12, 2)->nullable();
            $table->string('currency', 3)->default('BRL');
            $table->string('image_url')->nullable();
            $table->string('checkout_url')->nullable();
            $table->boolean('is_active')->default(true);
            $table->unsignedSmallInteger('sort_order')->default(0);
            $table->timestamps();

            $table->index(['category', 'is_active']);
            $table->index(['academy_company_id', 'is_active']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('shop_catalog_products');
    }
};