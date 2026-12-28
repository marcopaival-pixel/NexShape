<?php

namespace Tests\Feature;

use Tests\TestCase;

class WorkerHeartbeatCommandsTest extends TestCase
{
    public function test_rejects_invalid_worker_role(): void
    {
        $this->artisan('nexshape:worker-heartbeat', ['role' => 'invalid'])->assertFailed();
        $this->artisan('nexshape:worker-healthcheck', ['role' => 'invalid'])->assertFailed();
    }
}