<?php

namespace Database\Seeders\Concerns;

use App\Support\Seeding\SeederEnvironment;

trait GuardsSeederEnvironment
{
    protected function abortIfProduction(): void
    {
        SeederEnvironment::abortIfProduction(static::class);
    }

    protected function abortUnlessQaEnvironment(): void
    {
        SeederEnvironment::abortUnlessQaEnvironment(static::class);
    }
}