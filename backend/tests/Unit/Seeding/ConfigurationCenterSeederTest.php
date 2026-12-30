<?php

namespace Tests\Unit\Seeding;

use App\Models\AdminEntity;
use App\Models\AdminField;
use Database\Seeders\ConfigurationCenterSeeder;
use Illuminate\Support\Facades\Config;
use Illuminate\Support\Facades\Schema;
use Illuminate\Database\Schema\Blueprint;
use Tests\TestCase;

class ConfigurationCenterSeederTest extends TestCase
{
    protected function setUp(): void
    {
        parent::setUp();
        Config::set('app.env', 'testing');

        if (! Schema::hasTable('admin_entities')) {
            Schema::create('admin_entities', function (Blueprint $table) {
                $table->id();
                $table->string('name')->unique();
                $table->string('display_name');
                $table->string('table_name');
                $table->string('model_class');
                $table->text('description')->nullable();
                $table->string('icon')->default('heroicon-o-cube');
                $table->string('category')->default('General');
                $table->boolean('is_active')->default(true);
                $table->integer('sort_order')->default(0);
                $table->json('settings')->nullable();
                $table->timestamps();
                $table->softDeletes();
            });
        }

        if (! Schema::hasTable('admin_fields')) {
            Schema::create('admin_fields', function (Blueprint $table) {
                $table->id();
                $table->unsignedBigInteger('admin_entity_id');
                $table->string('name');
                $table->string('label');
                $table->string('type')->default('text');
                $table->boolean('is_required')->default(false);
                $table->boolean('is_readonly')->default(false);
                $table->boolean('is_searchable')->default(true);
                $table->boolean('is_filterable')->default(false);
                $table->boolean('is_sortable')->default(true);
                $table->boolean('is_visible_list')->default(true);
                $table->boolean('is_visible_form')->default(true);
                $table->string('default_value')->nullable();
                $table->string('placeholder')->nullable();
                $table->string('help_text')->nullable();
                $table->string('validation_rules')->nullable();
                $table->json('options')->nullable();
                $table->integer('sort_order')->default(0);
                $table->timestamps();
                $table->unique(['admin_entity_id', 'name']);
            });
        }
    }

    public function test_double_run_does_not_duplicate_entities_or_fields(): void
    {
        AdminEntity::query()->delete();
        AdminField::query()->delete();

        $this->seed(ConfigurationCenterSeeder::class);
        $entities = AdminEntity::query()->count();
        $fields = AdminField::query()->count();

        $this->seed(ConfigurationCenterSeeder::class);

        $this->assertSame($entities, AdminEntity::query()->count());
        $this->assertSame($fields, AdminField::query()->count());
        $this->assertGreaterThanOrEqual(2, $entities);
    }
}