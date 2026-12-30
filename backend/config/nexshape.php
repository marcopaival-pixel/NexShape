<?php

return [
    /*
    |--------------------------------------------------------------------------
    | Worker heartbeat (Docker healthchecks)
    |--------------------------------------------------------------------------
    */
    'worker_heartbeat_ttl_seconds' => (int) env('WORKER_HEARTBEAT_TTL_SECONDS', 120),
    'worker_heartbeat_max_age_seconds' => (int) env('WORKER_HEARTBEAT_MAX_AGE_SECONDS', 90),

    /*
    |--------------------------------------------------------------------------
    | Build / release (imagem Docker — sem secrets)
    |--------------------------------------------------------------------------
    */
    'build_version' => env('NEXSHAPE_BUILD_VERSION', ''),

    /*
    |--------------------------------------------------------------------------
    | Laravel Pulse worker (Docker)
    |--------------------------------------------------------------------------
    |
    | pulse:work é processo de longa duração. Ative o serviço Compose `pulse`
    | (profile) quando PULSE_INGEST_DRIVER=redis. Com driver storage, deixe false.
    |
    */
    'pulse_worker_enabled' => filter_var(
        env(
            'NEXSHAPE_PULSE_WORKER_ENABLED',
            env('PULSE_INGEST_DRIVER', 'storage') === 'redis'
        ),
        FILTER_VALIDATE_BOOL
    ),
];