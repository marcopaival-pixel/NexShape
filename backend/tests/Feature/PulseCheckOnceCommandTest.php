<?php

namespace Tests\Feature;

use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\Schedule;
use Tests\TestCase;

class PulseCheckOnceCommandTest extends TestCase
{
    public function test_pulse_check_once_exits_successfully_with_storage_ingest(): void
    {
        config([
            'pulse.enabled' => true,
            'pulse.ingest.driver' => 'storage',
        ]);

        $exit = Artisan::call('pulse:check', ['--once' => true]);

        $this->assertSame(0, $exit);
    }

    public function test_pulse_check_once_respects_disabled_pulse(): void
    {
        config(['pulse.enabled' => false]);

        $exit = Artisan::call('pulse:check', ['--once' => true]);

        $this->assertSame(0, $exit);
    }

    public function test_schedule_never_registers_pulse_work(): void
    {
        foreach (Schedule::events() as $event) {
            $cmd = (string) ($event->command ?? $event->description ?? '');
            $this->assertStringNotContainsString('pulse:work', $cmd);
        }
    }
}