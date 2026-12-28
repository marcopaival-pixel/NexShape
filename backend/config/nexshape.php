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
];