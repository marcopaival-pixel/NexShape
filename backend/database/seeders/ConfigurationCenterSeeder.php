<?php

namespace Database\Seeders;

use App\Models\AdminEntity;
use App\Models\AdminField;
use App\Support\Seeding\SeederEnvironment;
use Illuminate\Database\Seeder;
use Illuminate\Support\Facades\Schema;

/**
 * Metadados idempotentes do Centro de Configuração.
 *
 * Ambientes: local, staging, production, testing (via {@see SeederEnvironment::allowsConfigurationCenterBootstrap()}).
 * Campos já existentes não são sobrescritos (preserva customizações do administrador).
 */
class ConfigurationCenterSeeder extends Seeder
{
    public function run(): void
    {
        SeederEnvironment::abortUnlessConfigurationCenterEnvironment(static::class);

        if (! Schema::hasTable('admin_entities') || ! Schema::hasTable('admin_fields')) {
            $this->command?->warn('ConfigurationCenterSeeder: tabelas admin_entities/admin_fields ausentes — execute migrate.');

            return;
        }

        $this->seedMusclesEntity();
        $this->seedExercisesEntity();
    }

    private function seedMusclesEntity(): void
    {
        $entity = $this->ensureEntity('muscles', [
            'display_name' => 'Grupos Musculares',
            'table_name' => 'muscles',
            'model_class' => 'App\Models\Muscle',
            'icon' => 'heroicon-o-user',
            'category' => 'Cadastros Mestre',
        ]);

        $this->ensureField($entity, 'name', [
            'label' => 'Nome',
            'type' => 'text',
            'is_required' => true,
            'is_searchable' => true,
            'sort_order' => 1,
        ]);
        $this->ensureField($entity, 'group_id', [
            'label' => 'ID do Grupo',
            'type' => 'number',
            'sort_order' => 2,
        ]);
        $this->ensureField($entity, 'type', [
            'label' => 'Tipo',
            'type' => 'text',
            'sort_order' => 3,
        ]);
        $this->ensureField($entity, 'is_active', [
            'label' => 'Ativo',
            'type' => 'boolean',
            'sort_order' => 4,
        ]);
    }

    private function seedExercisesEntity(): void
    {
        $entity = $this->ensureEntity('exercises', [
            'display_name' => 'Exercícios',
            'table_name' => 'exercises_catalog',
            'model_class' => 'App\Models\ExerciseCatalog',
            'icon' => 'heroicon-o-fire',
            'category' => 'Cadastros Mestre',
        ]);

        $this->ensureField($entity, 'name', [
            'label' => 'Nome',
            'type' => 'text',
            'is_required' => true,
            'is_searchable' => true,
            'sort_order' => 1,
        ]);
        $this->ensureField($entity, 'muscle_group', [
            'label' => 'Grupo Muscular',
            'type' => 'text',
            'is_filterable' => true,
            'sort_order' => 2,
        ]);
        $this->ensureField($entity, 'equipment', [
            'label' => 'Equipamento',
            'type' => 'text',
            'is_filterable' => true,
            'sort_order' => 3,
            'help_text' => 'Valores canônicos: Barra, Halteres, Máquina, Polia, etc.',
        ]);
        $this->ensureField($entity, 'difficulty', [
            'label' => 'Dificuldade',
            'type' => 'select',
            'options' => [
                'choices' => [
                    'beginner' => 'Iniciante',
                    'intermediate' => 'Intermediário',
                    'advanced' => 'Avançado',
                ],
            ],
            'sort_order' => 4,
        ]);
        $this->ensureField($entity, 'instructions', [
            'label' => 'Instruções',
            'type' => 'textarea',
            'sort_order' => 5,
        ]);
        $this->ensureField($entity, 'video_url', [
            'label' => 'URL do Vídeo',
            'type' => 'text',
            'sort_order' => 6,
        ]);
        $this->ensureField($entity, 'is_active', [
            'label' => 'Ativo',
            'type' => 'boolean',
            'sort_order' => 7,
        ]);
    }

    /**
     * @param  array<string, mixed>  $bootstrap
     */
    private function ensureEntity(string $name, array $bootstrap): AdminEntity
    {
        $entity = AdminEntity::query()->firstOrNew(['name' => $name]);

        if (! $entity->exists) {
            $entity->fill(array_merge($bootstrap, ['is_active' => true]));
            $entity->save();

            return $entity;
        }

        $integrity = [];
        if (! $entity->table_name) {
            $integrity['table_name'] = $bootstrap['table_name'];
        }
        if (! $entity->model_class) {
            $integrity['model_class'] = $bootstrap['model_class'];
        }

        if ($integrity !== []) {
            $entity->fill($integrity);
            $entity->save();
        }

        return $entity;
    }

    /**
     * Cria campo somente se ausente — não atualiza definições existentes.
     *
     * @param  array<string, mixed>  $attributes
     */
    private function ensureField(AdminEntity $entity, string $fieldName, array $attributes): void
    {
        $exists = AdminField::query()
            ->where('admin_entity_id', $entity->id)
            ->where('name', $fieldName)
            ->exists();

        if ($exists) {
            return;
        }

        AdminField::query()->create(array_merge($attributes, [
            'admin_entity_id' => $entity->id,
            'name' => $fieldName,
        ]));
    }
}