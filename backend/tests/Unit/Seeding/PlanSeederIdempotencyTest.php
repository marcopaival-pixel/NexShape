<?php

namespace Tests\Unit\Seeding;

use App\Models\Plan;
use Database\Seeders\PlanSeeder;
use Database\Seeders\RolesAndPermissionsSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

/**
 * @group mysql
 */
class PlanSeederIdempotencyTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        if (env('DB_CONNECTION', 'sqlite') !== 'mysql') {
            $this->markTestSkipped('PlanSeeder idempotency requires MySQL migrations.');
        }

        parent::setUp();
    }

    public function test_plan_seeder_preserves_custom_price_on_rerun(): void
    {
        $this->seed(RolesAndPermissionsSeeder::class);
        $this->seed(PlanSeeder::class);

        $plan = Plan::query()->where('code', 'student_premium')->firstOrFail();
        $plan->price = 99.99;
        $plan->save();

        $this->seed(PlanSeeder::class);

        $plan->refresh();
        $this->assertSame('99.99', (string) $plan->price);
        $this->assertSame(1, Plan::query()->where('code', 'student_premium')->count());
    }
}