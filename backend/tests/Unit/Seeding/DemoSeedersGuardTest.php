<?php

namespace Tests\Unit\Seeding;

use Database\Seeders\ClinicSeeder;
use Database\Seeders\CommunitySeeder;
use RuntimeException;
use Tests\TestCase;

class DemoSeedersGuardTest extends TestCase
{
    public function test_community_seeder_blocks_production(): void
    {
        $previous = config('app.env');
        config(['app.env' => 'production']);

        try {
            $this->expectException(RuntimeException::class);
            $this->expectExceptionMessage('CommunitySeeder');
            (new CommunitySeeder)->run();
        } finally {
            config(['app.env' => $previous]);
        }
    }

    public function test_clinic_seeder_blocks_production(): void
    {
        $previous = config('app.env');
        config(['app.env' => 'production']);

        try {
            $this->expectException(RuntimeException::class);
            $this->expectExceptionMessage('ClinicSeeder');
            (new ClinicSeeder)->run();
        } finally {
            config(['app.env' => $previous]);
        }
    }
}