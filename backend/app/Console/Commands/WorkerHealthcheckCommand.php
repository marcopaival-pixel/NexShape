<?php

namespace App\Console\Commands;

use Illuminate\Console\Command;
use Illuminate\Support\Facades\Redis;

class WorkerHealthcheckCommand extends Command
{
    protected $signature = 'nexshape:worker-healthcheck {role : queue|scheduler|reverb|pulse}';

    protected $description = 'Healthcheck Docker: heartbeat fresco + Redis (+ ingest Pulse quando role=pulse)';

    public function handle(): int
    {
        $role = (string) $this->argument('role');
        if (! in_array($role, ['queue', 'scheduler', 'reverb', 'pulse'], true)) {
            return self::FAILURE;
        }

        try {
            Redis::connection()->ping();
        } catch (\Throwable) {
            return self::FAILURE;
        }

        if ($role === 'pulse' && ! config('nexshape.pulse_worker_enabled', false)) {
            return self::FAILURE;
        }

        $key = "nexshape:worker:heartbeat:{$role}";
        $raw = Redis::get($key);
        if ($raw === null || $raw === false || $raw === '') {
            return self::FAILURE;
        }

        $ts = (int) $raw;
        $maxAge = max(45, (int) config('nexshape.worker_heartbeat_max_age_seconds', 90));
        if ($ts <= 0 || (time() - $ts) > $maxAge) {
            return self::FAILURE;
        }

        return self::SUCCESS;
    }
}