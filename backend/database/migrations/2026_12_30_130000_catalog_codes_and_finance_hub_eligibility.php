<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (Schema::hasTable('exercises_catalog')) {
            Schema::table('exercises_catalog', function (Blueprint $table) {
                if (! Schema::hasColumn('exercises_catalog', 'catalog_code')) {
                    $table->string('catalog_code', 96)->nullable()->after('id');
                    $table->unique('catalog_code');
                }
                if (! Schema::hasColumn('exercises_catalog', 'is_system_catalog')) {
                    $table->boolean('is_system_catalog')->default(false)->after('is_active');
                }
            });
        }

        if (Schema::hasTable('payments')) {
            Schema::table('payments', function (Blueprint $table) {
                if (! Schema::hasColumn('payments', 'finance_hub_eligible')) {
                    $table->boolean('finance_hub_eligible')->default(true)->after('status');
                }
                if (! Schema::hasColumn('payments', 'data_origin')) {
                    $table->string('data_origin', 32)->default('live')->after('finance_hub_eligible');
                }
            });
        }

        if (Schema::hasTable('payment_webhook_logs')) {
            Schema::table('payment_webhook_logs', function (Blueprint $table) {
                if (! Schema::hasColumn('payment_webhook_logs', 'is_synthetic')) {
                    $table->boolean('is_synthetic')->default(false)->after('external_id');
                }
                if (! Schema::hasColumn('payment_webhook_logs', 'finance_hub_eligible')) {
                    $table->boolean('finance_hub_eligible')->default(true)->after('is_synthetic');
                }
            });

            DB::table('payment_webhook_logs')
                ->where('external_id', 'like', 'synthetic_test_%')
                ->update([
                    'is_synthetic' => true,
                    'finance_hub_eligible' => false,
                ]);
        }
    }

    public function down(): void
    {
        if (Schema::hasTable('exercises_catalog')) {
            Schema::table('exercises_catalog', function (Blueprint $table) {
                if (Schema::hasColumn('exercises_catalog', 'catalog_code')) {
                    $table->dropUnique(['catalog_code']);
                    $table->dropColumn('catalog_code');
                }
                if (Schema::hasColumn('exercises_catalog', 'is_system_catalog')) {
                    $table->dropColumn('is_system_catalog');
                }
            });
        }

        if (Schema::hasTable('payments')) {
            Schema::table('payments', function (Blueprint $table) {
                foreach (['data_origin', 'finance_hub_eligible'] as $col) {
                    if (Schema::hasColumn('payments', $col)) {
                        $table->dropColumn($col);
                    }
                }
            });
        }

        if (Schema::hasTable('payment_webhook_logs')) {
            Schema::table('payment_webhook_logs', function (Blueprint $table) {
                foreach (['finance_hub_eligible', 'is_synthetic'] as $col) {
                    if (Schema::hasColumn('payment_webhook_logs', $col)) {
                        $table->dropColumn($col);
                    }
                }
            });
        }
    }
};