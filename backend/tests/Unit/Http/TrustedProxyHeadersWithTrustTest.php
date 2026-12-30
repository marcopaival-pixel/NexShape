<?php

namespace Tests\Unit\Http;

use Illuminate\Contracts\Console\Kernel;
use Illuminate\Foundation\Application;
use Illuminate\Http\Request;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

class TrustedProxyHeadersWithTrustTest extends TestCase
{
    public function createApplication(): Application
    {
        $_ENV['TRUSTED_PROXIES'] = '10.0.0.1';
        $_SERVER['TRUSTED_PROXIES'] = '10.0.0.1';
        putenv('TRUSTED_PROXIES=10.0.0.1');

        $app = require __DIR__.'/../../../bootstrap/app.php';
        $app->make(Kernel::class)->bootstrap();

        return $app;
    }

    #[Test]
    public function trusted_proxy_headers_apply_from_configured_proxy_ip(): void
    {
        $request = Request::create(
            'http://homolog-nexshape.paivatech.com.br/up',
            'GET',
            [],
            [],
            [],
            [
                'REMOTE_ADDR' => '10.0.0.1',
                'HTTP_X_FORWARDED_PROTO' => 'https',
                'HTTP_X_FORWARDED_HOST' => 'homolog-nexshape.paivatech.com.br',
                'HTTP_X_FORWARDED_PORT' => '443',
            ]
        );

        $this->app->instance('request', $request);
        $this->app->make(\Illuminate\Contracts\Http\Kernel::class)->handle($request);

        $this->assertTrue($request->secure());
        $this->assertSame('homolog-nexshape.paivatech.com.br', $request->getHost());
    }
}