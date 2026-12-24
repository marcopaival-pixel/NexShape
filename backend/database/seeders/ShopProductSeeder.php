<?php

namespace Database\Seeders;

use App\Models\ShopProduct;
use Illuminate\Database\Seeder;

class ShopProductSeeder extends Seeder
{
    public function run(): void
    {
        $samples = [
            [
                'category' => ShopProduct::CATEGORY_SUPPLEMENTS,
                'name' => 'Whey Protein NexShape Partner',
                'description' => 'Proteina para recuperacao pos-treino. Oferta parceiro (checkout externo).',
                'price' => 149.90,
                'checkout_url' => 'https://example.com/shop/whey',
                'sort_order' => 10,
            ],
            [
                'category' => ShopProduct::CATEGORY_APPAREL,
                'name' => 'Camiseta treino NexShape',
                'description' => 'Modelagem leve para academia e corrida.',
                'price' => 89.90,
                'sort_order' => 20,
            ],
            [
                'category' => ShopProduct::CATEGORY_COURSES,
                'name' => 'Curso: Nutricao aplicada ao aluno',
                'description' => 'Conteudo digital com parceiro academico.',
                'price' => 199.00,
                'sort_order' => 30,
            ],
        ];

        foreach ($samples as $row) {
            ShopProduct::query()->firstOrCreate(
                [
                    'academy_company_id' => null,
                    'name' => $row['name'],
                ],
                array_merge($row, [
                    'academy_company_id' => null,
                    'currency' => 'BRL',
                    'is_active' => true,
                ])
            );
        }
    }
}
