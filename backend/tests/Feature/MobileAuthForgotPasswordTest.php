<?php

namespace Tests\Feature;

use Illuminate\Support\Facades\Password;
use Tests\TestCase;

class MobileAuthForgotPasswordTest extends TestCase
{
    public function test_forgot_password_returns_generic_message_for_unknown_email(): void
    {
        Password::shouldReceive('broker')
            ->once()
            ->andReturnSelf();

        Password::shouldReceive('sendResetLink')
            ->once()
            ->with(['email' => 'desconhecido@example.com'])
            ->andReturn(Password::INVALID_USER);

        $response = $this->postJson('/api/v1/auth/forgot-password', [
            'email' => 'desconhecido@example.com',
        ]);

        $response->assertOk();
        $response->assertJson([
            'message' => 'Se o e-mail estiver cadastrado, você receberá instruções para redefinir a senha.',
        ]);
    }
}