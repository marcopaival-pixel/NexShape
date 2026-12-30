<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (Schema::hasTable('plans') && ! Schema::hasColumn('plans', 'code')) {
            Schema::table('plans', function (Blueprint $table) {
                $table->string('code', 64)->nullable()->after('id');
                $table->unique('code');
            });
        }

        if (Schema::hasTable('ai_credits_packages') && ! Schema::hasColumn('ai_credits_packages', 'code')) {
            Schema::table('ai_credits_packages', function (Blueprint $table) {
                $table->string('code', 64)->nullable()->after('id');
                $table->unique('code');
            });
        }
    }

    public function down(): void
    {
        if (Schema::hasTable('plans') && Schema::hasColumn('plans', 'code')) {
            Schema::table('plans', function (Blueprint $table) {
                $table->dropUnique(['code']);
                $table->dropColumn('code');
            });
        }

        if (Schema::hasTable('ai_credits_packages') && Schema::hasColumn('ai_credits_packages', 'code')) {
            Schema::table('ai_credits_packages', function (Blueprint $table) {
                $table->dropUnique(['code']);
                $table->dropColumn('code');
            });
        }
    }
};