<?php

namespace Tests\Unit\Seeding;

use App\Support\Seeding\SeederEnvironment;
use Database\Seeders\TestEnvironmentSeeder;
use RuntimeException;
use Tests\TestCase;

class SeederEnvironmentGuardTest extends TestCase
{
    public function test_test_environment_seeder_aborts_in_production(): void
    {
        $previous = config('app.env');
        config(['app.env' => 'production']);

        try {
            $this->expectException(RuntimeException::class);
            $this->expectExceptionMessage('TestEnvironmentSeeder');

            (new TestEnvironmentSeeder)->run();
        } finally {
            config(['app.env' => $previous]);
        }
    }

    public function test_master_password_required_in_staging(): void
    {
        config(['app.env' => 'staging']);
        putenv('MASTER_USER_PASSWORD');
        unset($_ENV['MASTER_USER_PASSWORD'], $_SERVER['MASTER_USER_PASSWORD']);

        $this->expectException(RuntimeException::class);
        $this->expectExceptionMessage('MASTER_USER_PASSWORD');

        SeederEnvironment::requireBootstrapSecret('MASTER_USER_PASSWORD', 'teste');
    }
}