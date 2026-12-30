<?php

namespace App\Console;

use Illuminate\Support\Facades\Schedule;

/**
 * Tarefas agendadas NexShape — políticas de concorrência e ambiente.
 *
 * Workers de longa duração (queue:work, schedule:work, pulse:work, reverb:start) vivem
 * em serviços Docker dedicados; nunca registar pulse:work aqui.
 *
 * @see docs/incidents/SCHEDULER_OOM_2026-12-30.md
 * @see docs/incidents/SCHEDULER_TASK_TIMEOUTS.md (mutex withoutOverlapping ≠ timeout de execução)
 */
final class NexShapeSchedule
{
    public static function register(): void
    {
        self::registerOperations();
        self::registerBackups();
        self::registerAiCredits();
        self::registerUserMaintenance();
        self::registerLogMaintenance();
        self::registerCommissions();
        self::registerPulseMaintenance();
    }

    private static function registerOperations(): void
    {
        Schedule::command('system:monitor')
            ->everyMinute()
            ->withoutOverlapping(5)
            ->description('Heartbeat operacional + alertas (DB/queue/cache/disco)');
    }

    private static function registerBackups(): void
    {
        Schedule::command('backup:clean')
            ->daily()
            ->at('01:00')
            ->withoutOverlapping(30)
            ->environments(['production', 'staging']);

        Schedule::command('backup:run')
            ->daily()
            ->at('02:00')
            ->withoutOverlapping(60)
            ->environments(['production', 'staging']);
    }

    private static function registerAiCredits(): void
    {
        Schedule::command('ai:credits-renew')
            ->daily()
            ->at('00:01')
            ->withoutOverlapping(15);
    }

    private static function registerUserMaintenance(): void
    {
        Schedule::command('app:clean-unverified-users')
            ->hourly()
            ->withoutOverlapping(10);
    }

    private static function registerLogMaintenance(): void
    {
        Schedule::command('app:purge-old-logs --days=15 --force')
            ->dailyAt('03:00')
            ->withoutOverlapping(30);

        Schedule::command('ai:prune-orchestrator-logs --force')
            ->weeklyOn(1, '03:15')
            ->withoutOverlapping(30);

        Schedule::command('evolution:prune-session-analyses --months=12 --per-user=100 --force')
            ->weeklyOn(1, '03:30')
            ->withoutOverlapping(30);

        Schedule::command('evolution:prune-reports --days=180 --force')
            ->weeklyOn(1, '03:45')
            ->withoutOverlapping(30);

        Schedule::command('evolution:prune-photos --days=730 --force')
            ->monthlyOn(1, '04:00')
            ->withoutOverlapping(60);
    }

    private static function registerCommissions(): void
    {
        Schedule::command('commissions:release-available')
            ->hourly()
            ->withoutOverlapping(10);

        Schedule::command('commissions:cleanup-orphans')
            ->dailyAt('04:15')
            ->withoutOverlapping(15);
    }

    private static function registerPulseMaintenance(): void
    {
        if (! config('pulse.enabled', true)) {
            return;
        }

        // Com PULSE_INGEST_DRIVER=storage os recorders gravam direto; --once evita loop infinito do comando.
        Schedule::command('pulse:check --once')
            ->everyFiveMinutes()
            ->withoutOverlapping(10)
            ->onOneServer()
            ->when(fn (): bool => (string) config('pulse.ingest.driver') === 'storage')
            ->description('Pulse: snapshot servidor (ingest storage)');
    }
}