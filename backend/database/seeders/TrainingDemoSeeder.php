<?php

namespace Database\Seeders;

use App\Models\TrainingLesson;
use App\Models\TrainingModule;
use App\Support\Seeding\SeederEnvironment;
use Database\Seeders\Concerns\GuardsSeederEnvironment;
use Illuminate\Database\Seeder;

/**
 * Módulos educacionais demonstrativos (sem URLs de vídeo externas).
 * Não faz parte do catálogo de produção.
 */
class TrainingDemoSeeder extends Seeder
{
    use GuardsSeederEnvironment;

    public const DEMO_SLUG_PREFIX = 'demo-onboarding-';

    public function run(): void
    {
        $this->abortIfProduction();
        $this->abortUnlessQaEnvironment();

        $modules = [
            [
                'slug' => self::DEMO_SLUG_PREFIX.'welcome',
                'title' => 'Bem-vindo ao NexShape',
                'description' => 'Tour introdutório da plataforma (conteúdo demonstrativo).',
                'order' => 1,
                'lessons' => [
                    [
                        'slug' => self::DEMO_SLUG_PREFIX.'platform-tour',
                        'title' => 'Tour pela Plataforma',
                        'content' => 'Visão geral de treinos, nutrição e comunidade.',
                        'order' => 1,
                    ],
                    [
                        'slug' => self::DEMO_SLUG_PREFIX.'profile-goals',
                        'title' => 'Configurando seu Perfil e Metas',
                        'content' => 'Cadastro, metas e preferências iniciais.',
                        'order' => 2,
                    ],
                ],
            ],
            [
                'slug' => self::DEMO_SLUG_PREFIX.'nutrition',
                'title' => 'Nutrição e Performance',
                'description' => 'Fundamentos de nutrição no NexShape (demonstrativo).',
                'order' => 2,
                'lessons' => [
                    [
                        'slug' => self::DEMO_SLUG_PREFIX.'macros',
                        'title' => 'O Poder dos Macronutrientes',
                        'content' => 'Proteínas, carboidratos e gorduras no diário alimentar.',
                        'order' => 1,
                    ],
                ],
            ],
            [
                'slug' => self::DEMO_SLUG_PREFIX.'training',
                'title' => 'Treinamento Inteligente',
                'description' => 'Conceitos de execução e carga (demonstrativo).',
                'order' => 3,
                'lessons' => [
                    [
                        'slug' => self::DEMO_SLUG_PREFIX.'rpe',
                        'title' => 'Entendendo a RPE (Esforço Percebido)',
                        'content' => 'Como registrar esforço percebido nos treinos.',
                        'order' => 1,
                    ],
                ],
            ],
        ];

        foreach ($modules as $moduleData) {
            $lessons = $moduleData['lessons'];
            unset($moduleData['lessons']);

            $module = TrainingModule::query()->updateOrCreate(
                ['slug' => $moduleData['slug']],
                [
                    'title' => $moduleData['title'],
                    'description' => $moduleData['description'],
                    'order' => $moduleData['order'],
                    'is_active' => true,
                ]
            );

            foreach ($lessons as $lessonData) {
                TrainingLesson::query()->updateOrCreate(
                    [
                        'module_id' => $module->id,
                        'slug' => $lessonData['slug'],
                    ],
                    [
                        'title' => $lessonData['title'],
                        'content' => $lessonData['content'],
                        'order' => $lessonData['order'],
                        'video_url' => null,
                        'is_active' => true,
                    ]
                );
            }
        }

        $this->command?->info('TrainingDemoSeeder: módulos demo (prefixo '.self::DEMO_SLUG_PREFIX.') em '.SeederEnvironment::appEnv());
    }
}