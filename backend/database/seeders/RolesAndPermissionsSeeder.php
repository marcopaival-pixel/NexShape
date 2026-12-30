<?php

namespace Database\Seeders;

use App\Models\Permission;
use App\Models\Role;
use Illuminate\Database\Seeder;

class RolesAndPermissionsSeeder extends Seeder
{
    public function run(): void
    {
        $permissions = [
            ['name' => 'admin.access', 'label' => 'Acesso ao Painel Admin'],
            ['name' => 'portal.access', 'label' => 'Acesso ao Portal Usuário'],
            ['name' => 'users.view', 'label' => 'Visualizar Usuários'],
            ['name' => 'users.create', 'label' => 'Cadastrar Usuários'],
            ['name' => 'users.edit', 'label' => 'Editar Usuários'],
            ['name' => 'users.delete', 'label' => 'Excluir Usuários'],
            ['name' => 'finance.access', 'label' => 'Acesso ao Financeiro'],
            ['name' => 'support.access', 'label' => 'Acesso ao Suporte'],
            ['name' => 'training.manage', 'label' => 'Gerenciar Treinos'],
            ['name' => 'reception.access', 'label' => 'Acesso à Recepção'],
            ['name' => 'pdf.templates.manage', 'label' => 'Gerir modelos de PDF'],
            ['name' => 'pdf.documents.generate', 'label' => 'Gerar documentos PDF'],
            ['name' => 'pdf.history.view', 'label' => 'Ver histórico de PDFs oficiais'],
            ['name' => 'pdf.document.cancel', 'label' => 'Cancelar documento PDF (validação)'],
            ['name' => 'pdf.document.sign', 'label' => 'Assinar documentos PDF'],
            ['name' => 'pdf.delivery.email', 'label' => 'Enviar / reenviar PDF por e-mail'],
            ['name' => 'pdf.delivery.whatsapp', 'label' => 'Enviar / reenviar PDF por WhatsApp'],
            ['name' => 'pdf.companies.manage', 'label' => 'Gerir empresas e unidades (PDF / multi-tenant)'],
            ['name' => 'pdf.integrations.view', 'label' => 'Ver integrações e configuração técnica PDF'],
            ['name' => 'configuration-center.access', 'label' => 'Centro de Configuração (CRUD dinâmico e auditoria)'],
        ];

        foreach ($permissions as $p) {
            Permission::updateOrCreate(['name' => $p['name']], $p);
        }

        $permissionIds = fn (array $names) => Permission::query()->whereIn('name', $names)->pluck('id');

        $desPermissions = $permissionIds([
            'admin.access',
            'portal.access',
            'support.access',
            'configuration-center.access',
            'users.view',
            'users.edit',
            'training.manage',
            'pdf.templates.manage',
            'pdf.documents.generate',
            'pdf.history.view',
            'pdf.document.sign',
            'pdf.integrations.view',
            'pdf.delivery.email',
        ]);

        $roles = [
            [
                'name' => 'admin',
                'label' => 'Administrador',
                'description' => 'Acesso total ao sistema',
                'permissions' => Permission::all()->pluck('id'),
            ],
            [
                'name' => 'manager',
                'label' => 'Administrador da Clínica',
                'description' => 'Gestão operacional, usuários e configurações da clínica',
                'permissions' => $permissionIds([
                    'admin.access',
                    'configuration-center.access',
                    'users.view',
                    'pdf.templates.manage',
                    'pdf.documents.generate',
                    'pdf.history.view',
                    'pdf.document.cancel',
                    'pdf.document.sign',
                    'pdf.delivery.email',
                    'pdf.delivery.whatsapp',
                    'pdf.companies.manage',
                    'pdf.integrations.view',
                ]),
            ],
            [
                'name' => 'instructor',
                'label' => 'Instrutor',
                'description' => 'Treinos, alunos e emissão / assinatura de PDFs',
                'permissions' => $permissionIds([
                    'admin.access',
                    'portal.access',
                    'training.manage',
                    'users.view',
                    'pdf.documents.generate',
                    'pdf.document.sign',
                    'pdf.history.view',
                ]),
            ],
            [
                'name' => 'professional',
                'label' => 'Profissional',
                'description' => 'Gerenciamento de pacientes, treinos e avaliações',
                'permissions' => $permissionIds([
                    'admin.access',
                    'portal.access',
                    'training.manage',
                    'users.view',
                    'pdf.documents.generate',
                    'pdf.document.sign',
                    'pdf.history.view',
                ]),
            ],
            [
                'name' => 'aluno',
                'label' => 'Aluno',
                'description' => 'Perfil básico de acesso à plataforma',
                'permissions' => $permissionIds(['portal.access']),
            ],
            [
                'name' => 'receptionist',
                'label' => 'Recepcionista / Atendente',
                'description' => 'Atendimento, cadastro de alunos e presença',
                'permissions' => $permissionIds([
                    'admin.access',
                    'portal.access',
                    'reception.access',
                    'users.view',
                    'users.create',
                    'pdf.documents.generate',
                    'pdf.history.view',
                    'pdf.delivery.email',
                    'pdf.delivery.whatsapp',
                ]),
            ],
            [
                'name' => 'finance',
                'label' => 'Financeiro',
                'description' => 'Acesso a relatórios financeiros e cobranças',
                'permissions' => $permissionIds([
                    'admin.access',
                    'portal.access',
                    'finance.access',
                    'users.view',
                    'pdf.documents.generate',
                    'pdf.history.view',
                    'pdf.delivery.email',
                ]),
            ],
            [
                'name' => 'supervisor',
                'label' => 'Supervisor',
                'description' => 'Supervisão operacional (alinhado ao gerente)',
                'permissions' => $permissionIds([
                    'admin.access',
                    'users.view',
                    'pdf.templates.manage',
                    'pdf.documents.generate',
                    'pdf.history.view',
                    'pdf.document.cancel',
                    'pdf.document.sign',
                    'pdf.delivery.email',
                    'pdf.delivery.whatsapp',
                    'pdf.companies.manage',
                    'pdf.integrations.view',
                ]),
            ],
            [
                'name' => 'representative',
                'label' => 'Representante',
                'description' => 'Parceiro comercial com foco em indicação e comissões',
                'permissions' => $permissionIds([
                    'admin.access',
                    'portal.access',
                ]),
            ],
            [
                'name' => 'paciente',
                'label' => 'Paciente',
                'description' => 'Acesso ao portal do paciente e acompanhamento',
                'permissions' => $permissionIds(['portal.access']),
            ],
            [
                'name' => 'des',
                'label' => 'DES',
                'description' => 'Desenvolvimento / suporte técnico (privilégios limitados)',
                'permissions' => $desPermissions,
            ],
            [
                'name' => 'personal',
                'label' => 'Personal Trainer',
                'description' => 'Profissional de educação física — gerencia alunos, treinos e avaliações individuais.',
                'permissions' => $permissionIds(['portal.access', 'training.manage', 'users.view']),
            ],
            [
                'name' => 'nutricionista',
                'label' => 'Nutricionista',
                'description' => 'Profissional de nutrição — gerencia pacientes, dietas e acompanhamento nutricional.',
                'permissions' => $permissionIds(['portal.access', 'training.manage', 'users.view']),
            ],
            [
                'name' => 'academia',
                'label' => 'Academia / Estúdio',
                'description' => 'Empresa B2B com múltiplos alunos e colaboradores vinculados.',
                'permissions' => $permissionIds(['portal.access', 'admin.access', 'users.view']),
            ],
        ];

        foreach ($roles as $r) {
            $rolePermissions = $r['permissions'];
            unset($r['permissions']);

            $role = Role::updateOrCreate(['name' => $r['name']], $r);
            $role->permissions()->syncWithoutDetaching($rolePermissions);
        }
    }
}