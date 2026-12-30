<?php

namespace Tests\Feature;

use Illuminate\Console\Scheduling\Event;
use Illuminate\Support\Facades\Schedule;
use Tests\TestCase;

class ScheduleArchitectureTest extends TestCase
{
    /**
     * @return list<Event>
     */
    private function scheduledEvents(): array
    {
        return Schedule::events();
    }

    private function commandSignature(Event $event): string
    {
        if (isset($event->command)) {
            return (string) $event->command;
        }

        return (string) ($event->description ?? '');
    }

    public function test_pulse_work_is_not_a_periodic_scheduled_task(): void
    {
        foreach ($this->scheduledEvents() as $event) {
            $sig = $this->commandSignature($event);
            $this->assertStringNotContainsString(
                'pulse:work',
                $sig,
                'pulse:work é worker de longa duração e não pode constar no scheduler periódico.'
            );
        }
    }

    public function test_no_duplicate_pulse_work_or_schedule_work_entries(): void
    {
        $counts = [];
        foreach ($this->scheduledEvents() as $event) {
            $sig = $this->commandSignature($event);
            foreach (['pulse:work', 'schedule:work', 'schedule:run'] as $forbidden) {
                if (str_contains($sig, $forbidden)) {
                    $counts[$forbidden] = ($counts[$forbidden] ?? 0) + 1;
                }
            }
        }

        $this->assertSame([], $counts, 'Workers long-lived não devem ser agendados via Schedule.');
    }

    public function test_pulse_check_uses_once_flag_when_scheduled(): void
    {
        $pulseChecks = array_filter(
            $this->scheduledEvents(),
            fn (Event $event): bool => str_contains($this->commandSignature($event), 'pulse:check')
        );

        $this->assertNotEmpty($pulseChecks, 'pulse:check --once deve manter métricas com ingest storage.');

        foreach ($pulseChecks as $event) {
            $sig = $this->commandSignature($event);
            $this->assertStringContainsString('--once', $sig, 'pulse:check sem --once entra em loop infinito.');
        }
    }

    public function test_every_minute_tasks_use_without_overlapping(): void
    {
        foreach ($this->scheduledEvents() as $event) {
            $expr = (string) ($event->expression ?? '');
            if ($expr !== '* * * * *') {
                continue;
            }

            $sig = $this->commandSignature($event);
            $this->assertTrue(
                $event->withoutOverlapping,
                "Tarefa minutely deve usar withoutOverlapping: {$sig}"
            );
        }
    }

    public function test_scheduled_task_inventory_count(): void
    {
        $this->assertCount(
            13,
            $this->scheduledEvents(),
            'Inventário canónico: 13 tarefas em NexShapeSchedule (ver docs/incidents/SCHEDULER_OOM_2026-12-30.md).'
        );
    }

    public function test_overlapping_mutex_expires_within_one_day(): void
    {
        foreach ($this->scheduledEvents() as $event) {
            if (! $event->withoutOverlapping) {
                continue;
            }
            $sig = $this->commandSignature($event);
            $this->assertLessThanOrEqual(
                1440,
                (int) $event->expiresAt,
                "Mutex withoutOverlapping excessivo em: {$sig}"
            );
            $this->assertGreaterThan(0, (int) $event->expiresAt, "expiresAt inválido: {$sig}");
        }
    }
}