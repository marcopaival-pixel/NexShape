<?php

namespace Tests\Feature;

use App\Http\Middleware\CheckPremiumAccess;
use App\Models\ActiveRestFavorite;
use App\Models\User;
use Illuminate\Http\Request;
use Tests\TestCase;

class StudentProductionFixesTest extends TestCase
{
    public function test_paciente_role_does_not_bypass_premium_middleware(): void
    {
        $user = $this->createMock(User::class);
        $user->method('isAdministrator')->willReturn(false);
        $user->method('hasRole')->willReturnCallback(fn (string|array $roles) => in_array('paciente', (array) $roles, true));
        $user->method('hasPremiumAccess')->willReturn(false);

        $request = Request::create('/exercise', 'GET');
        $request->setUserResolver(fn () => $user);
        $request->headers->set('Accept', 'application/json');

        $middleware = new CheckPremiumAccess();
        $response = $middleware->handle($request, fn () => response('ok'));

        $this->assertEquals(403, $response->getStatusCode());
    }

    public function test_active_rest_favorite_exposes_user_relationship(): void
    {
        $favorite = new ActiveRestFavorite();

        $this->assertTrue(method_exists($favorite, 'user'));
        $this->assertNotNull($favorite->user());
    }
}
