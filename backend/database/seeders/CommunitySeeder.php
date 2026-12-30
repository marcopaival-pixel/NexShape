<?php

namespace Database\Seeders;

use App\Models\AcademyCompany;
use App\Models\CommunityPost;
use App\Models\CommunitySticker;
use App\Models\User;
use Database\Seeders\Concerns\GuardsSeederEnvironment;
use Illuminate\Database\Seeder;

/**
 * Conteúdo demonstrativo da comunidade — somente QA (fail-closed em produção).
 */
class CommunitySeeder extends Seeder
{
    use GuardsSeederEnvironment;

    private const SYNTHETIC_POST_MARKER = '[SYNTHETIC_DEMO]';

    public function run(): void
    {
        $this->abortIfProduction();
        $this->abortUnlessQaEnvironment();

        $stickers = [
            ['path' => 'images/stickers/go_hard.png', 'name' => 'Go Hard', 'category' => 'Training'],
            ['path' => 'images/stickers/eat_clean.png', 'name' => 'Eat Clean', 'category' => 'Diet'],
            ['path' => 'images/stickers/champion.png', 'name' => 'Champion', 'category' => 'Motivation'],
        ];

        foreach ($stickers as $s) {
            CommunitySticker::query()->updateOrCreate(
                ['path' => $s['path']],
                [
                    'name' => $s['name'],
                    'category' => $s['category'],
                    'is_active' => true,
                ]
            );
        }

        $admin = User::query()->where('is_admin', true)->first();
        if (! $admin) {
            return;
        }

        $companyId = $admin->academy_company_id
            ?? AcademyCompany::query()->where('slug', 'principal')->value('id');

        $content = self::SYNTHETIC_POST_MARKER.' Bem-vindos à Comunidade NexShape (post demo de homologação).';

        CommunityPost::query()->firstOrCreate(
            [
                'user_id' => $admin->id,
                'content' => $content,
            ],
            [
                'academy_company_id' => $companyId,
                'status' => 'approved',
                'visibility' => 'public',
                'activity_status' => 'Meta demo',
                'hashtags' => ['NexShape', 'Demo', 'Homologacao'],
            ]
        );
    }
}