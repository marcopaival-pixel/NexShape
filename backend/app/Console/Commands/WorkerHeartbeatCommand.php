<?php

namespace App\Console\Commands;

use Illuminate\Console\Command;
use Illuminate\Support\Facades\Redis;

class WorkerHeartbeatCommand extends Command
{
    protected $signature = 'nexshape:worker-heartbeat {role : queue|scheduler|reverb|pulse}';

    protected $description = 'Atualiza heartbeat Redis do worker (monitoração Docker/Coolify)';

    public function handle(): int
    {
        $role = (string) $this->argument('role');
        if (! in_array($role, ['queue', 'scheduler', 'reverb', 'pulse'], true)) {
            $this->error('Role inválida.');

            return self::FAILURE;
        }

        try {
            Redis::connection()->ping();
        } catch (\Throwable $e) {
            $this->error('Redis indisponível: '.$e->getMessage());

            return self::FAILURE;
        }

        $ttl = max(60, (int) config('nexshape.worker_heartbeat_ttl_seconds', 120));
        $key = "nexshape:worker:heartbeat:{$role}";
        Redis::setex($key, $ttl, (string) now()->timestamp);

        return self::SUCCESS;
    }
}