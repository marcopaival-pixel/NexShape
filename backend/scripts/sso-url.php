<?php
$base = dirname(__DIR__);
require $base . '/vendor/autoload.php';
$app = require $base . '/bootstrap/app.php';
$app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();
$secret = (string) (config('services.portal_central.sso_secret_key') ?: 'dev_suite_nexshape_fitness_secret_32ch');
$payload = [
    'uid' => 'hub-e2e',
    'email' => 'master@academia.com',
    'name' => 'Master',
    'role' => 'admin',
    'target' => 'hub-system',
    'exp' => time() + 120,
];
$hdr = rtrim(strtr(base64_encode(json_encode(['alg' => 'HS256', 'typ' => 'JWT'])), '+/', '-_'), '=');
$body = rtrim(strtr(base64_encode(json_encode($payload)), '+/', '-_'), '=');
$signed = $hdr.'.'.$body;
$sig = rtrim(strtr(base64_encode(hash_hmac('sha256', $signed, $secret, true)), '+/', '-_'), '=');
echo 'http://127.0.0.1:8000/auth/sso?token='.urlencode($signed.'.'.$sig);