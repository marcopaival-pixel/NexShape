<?php

use App\Http\Controllers\Admin\BugSurgeonAgentController;
use App\Http\Controllers\Admin\BugSurgeonController;
use App\Http\Controllers\Admin\AcademyCompanyController;
use App\Http\Controllers\Admin\AdminAreaController;
use App\Http\Controllers\Admin\ApiIntegrationController;
use App\Http\Controllers\Admin\CommercialDashboardController;
use App\Http\Controllers\Admin\CommercialProposalController;
use App\Http\Controllers\Admin\CouponController as AdminCouponController;
use App\Http\Controllers\Admin\CustomerSuccessController;
use App\Http\Controllers\Admin\EmailConfigController;
use App\Http\Controllers\Admin\EmailLogController;
use App\Http\Controllers\Admin\EmailTemplateController;
use App\Http\Controllers\Admin\GoalController;
use App\Http\Controllers\Admin\GroupAdminController;
use App\Http\Controllers\Admin\HistoricoPdfController;
use App\Http\Controllers\Admin\KnowledgeBaseController;
use App\Http\Controllers\Admin\LeadController;
use App\Http\Controllers\Admin\PaymentSettingController;
use App\Http\Controllers\Admin\PdfDocumentGeneratorController;
use App\Http\Controllers\Admin\PdfGenerationLogController;
use App\Http\Controllers\Admin\PdfSignatureController;
use App\Http\Controllers\Admin\PdfSuiteController;
use App\Http\Controllers\Admin\PdfTemplateController;
use App\Http\Controllers\Admin\PlanController;
use App\Http\Controllers\Admin\MonetizationController;
use App\Http\Controllers\Admin\RegistrationApprovalController;
use App\Http\Controllers\Admin\RoleController;
use App\Http\Controllers\Admin\RoleMenuPermissionController;
use App\Http\Controllers\Admin\SupportTicketController;
use App\Http\Controllers\Admin\TrainingController;
use App\Http\Controllers\Admin\EspecialidadeController;
use App\Http\Controllers\Admin\BackupController;
use App\Http\Controllers\Admin\DeployReleaseController;
use App\Http\Controllers\Admin\TenantBackupController;
use App\Http\Controllers\Admin\BulkImportController;
use App\Http\Controllers\Auth\LoginController;
use App\Http\Controllers\Admin\RepresentativeAdminController;
use App\Http\Controllers\Admin\AppBannerController;
use App\Http\Controllers\Admin\CommunityModerationController;
use App\Http\Controllers\Admin\ConfigurationCenter\DashboardController;
use App\Http\Controllers\Admin\ConfigurationCenter\EntityController;
use App\Http\Controllers\Admin\ConfigurationCenter\FieldController;
use App\Http\Controllers\Admin\ConfigurationCenter\DynamicCrudController;
use App\Http\Controllers\Admin\ConfigurationCenter\AuditController;
use App\Http\Controllers\OmniChatController;
use Illuminate\Support\Facades\Route;

// Painel Administrativo
Route::prefix('admin')->group(function () {
    
    // Login Administrativo
    Route::get('/login', [AdminAreaController::class, 'loginForm'])->name('admin.login');
    Route::post('/login', [LoginController::class, 'authenticate'])
        ->middleware('throttle:20,1')
        ->name('admin.login.submit');
    Route::post('/logout', [AdminAreaController::class, 'logout'])->name('admin.logout');

    // Agente Cursor (token BUG_SURGEON_AGENT_TOKEN — sem sessão web)
    Route::prefix('bug-surgeon/agent')->middleware('bug.surgeon.agent')->name('admin.bug-surgeon.agent.')->group(function () {
        Route::get('/incidents/by-code/{code}/context', [BugSurgeonAgentController::class, 'contextByCode'])->name('context-by-code');
        Route::post('/incidents/by-code/{code}/report', [BugSurgeonAgentController::class, 'submitReportByCode'])->name('report-by-code');
        Route::post('/incidents/by-code/{code}/ci-passed', [BugSurgeonAgentController::class, 'markCiPassedByCode'])->name('ci-passed-by-code');
        Route::get('/incidents/{incident}/context', [BugSurgeonAgentController::class, 'context'])->name('context');
        Route::post('/incidents/{incident}/report', [BugSurgeonAgentController::class, 'submitReport'])->name('report');
    });

    // Área Protegida Admin
    Route::middleware(['auth', 'admin'])->group(function () {
        Route::get('/', [AdminAreaController::class, 'dashboard'])->name('admin.dashboard');
        Route::get('/users', [AdminAreaController::class, 'users'])->name('admin.users');
        Route::get('/users/create', [AdminAreaController::class, 'createUser'])->name('admin.users.create');
        Route::post('/users/store', [AdminAreaController::class, 'storeUser'])->name('admin.users.store');
        Route::post('/users/{user:id}/toggle-status', [AdminAreaController::class, 'toggleUserStatus'])->name('admin.users.toggle-status');
        Route::get('/users/{user:id}/edit', [AdminAreaController::class, 'editUser'])->name('admin.users.edit');
        Route::post('/users/{user}/update', [AdminAreaController::class, 'updateUser'])->name('admin.users.update');
        Route::get('/users/{user}/update', fn($user) => redirect()->route('admin.users.edit', $user));
        Route::delete('/users/{user}', [AdminAreaController::class, 'destroyUser'])->name('admin.users.destroy');
        Route::get('/lgpd/export-user/{user}', [AdminAreaController::class, 'exportUserFullData'])->name('admin.lgpd.export-user');
        Route::post('/users/{user}/reset-password', [AdminAreaController::class, 'resetUserPassword'])->name('admin.security.reset-password');
        Route::post('/users/{user}/reset-and-email', [AdminAreaController::class, 'generateAndSendNewPassword'])->name('admin.security.reset-and-email');
        Route::post('/users/{user}/send-reset-link', [AdminAreaController::class, 'sendResetEmail'])->name('admin.security.send-reset-link');
        Route::post('/users/{user}/resend-verification', [AdminAreaController::class, 'resendVerificationEmail'])->name('admin.users.resend-verification');

        // RBAC & Permissões
        Route::get('/roles/permissions', [RoleMenuPermissionController::class, 'edit'])->name('admin.settings.permissions.menus');
        Route::post('/roles/permissions', [RoleMenuPermissionController::class, 'update'])->name('admin.settings.permissions.menus.update');
        Route::redirect('/roles/permissions/update', '/admin/roles/permissions', 301);

        Route::prefix('roles')->name('admin.roles.')->group(function () {
            Route::get('/', [RoleController::class, 'index'])->name('index');
            Route::get('/create', [RoleController::class, 'create'])->name('create');
            Route::post('/', [RoleController::class, 'store'])->name('store');
            Route::get('/{role}/edit', [RoleController::class, 'edit'])->name('edit');
            Route::post('/{role}/update', [RoleController::class, 'update'])->name('update');
            Route::delete('/{role}', [RoleController::class, 'destroy'])->name('delete');
        });

        // Aprovação de Cadastro
        Route::get('/registrations', [RegistrationApprovalController::class, 'index'])->name('admin.registrations.pending');
        Route::post('/registrations/{user}/approve', [RegistrationApprovalController::class, 'approve'])->name('admin.registrations.approve');
        Route::post('/registrations/{user}/reject', [RegistrationApprovalController::class, 'reject'])->name('admin.registrations.reject');

        // Configurações E-mail (Modularizado)
        Route::prefix('settings/email')->name('admin.settings.email.')->group(function () {
            Route::get('/providers', [EmailConfigController::class, 'index'])->name('providers');
            Route::get('/providers/{academyCompany}/edit', [EmailConfigController::class, 'edit'])->name('providers.edit');
            Route::post('/providers/{academyCompany}/update', [EmailConfigController::class, 'update'])->name('providers.update');
            Route::post('/test', [EmailConfigController::class, 'test'])->name('test');
            
            Route::get('/templates', [EmailTemplateController::class, 'index'])->name('templates.index');
            Route::get('/templates/create', [EmailTemplateController::class, 'create'])->name('templates.create');
            Route::post('/templates', [EmailTemplateController::class, 'store'])->name('templates.store');
            Route::get('/templates/{template}/edit', [EmailTemplateController::class, 'edit'])->name('templates.edit');
            Route::post('/templates/{template}/update', [EmailTemplateController::class, 'update'])->name('templates.update');
            
            Route::get('/logs', [EmailLogController::class, 'index'])->name('logs');
        });

        // Configurações Financeiras (Gateways)
        Route::get('/settings/payments', [PaymentSettingController::class, 'index'])->name('admin.settings.payments');
        Route::post('/settings/payments', [PaymentSettingController::class, 'store'])->name('admin.settings.payments.store');
        Route::post('/settings/payments/test', [PaymentSettingController::class, 'testConnection'])->name('admin.settings.payments.test');
        Route::post('/settings/payments/toggle', [PaymentSettingController::class, 'toggleGlobal'])->name('admin.settings.payments.toggle-global');
        Route::get('/settings/payments/webhooks', [PaymentSettingController::class, 'webhooks'])->name('admin.settings.payments.webhooks');

        // Gestão de Planos
        Route::prefix('plans')->name('admin.plans.')->group(function () {
            Route::get('/', [PlanController::class, 'index'])->name('index');
            Route::get('/create', [PlanController::class, 'create'])->name('create');
            Route::post('/store', [PlanController::class, 'store'])->name('store');
            Route::get('/{plan}/edit', [PlanController::class, 'edit'])->name('edit');
            Route::post('/{plan}/update', [PlanController::class, 'update'])->name('update');
            Route::post('/{plan}/toggle-status', [PlanController::class, 'toggleStatus'])->name('toggle-status');
        });

        // Gestão de Monetização e Limites (Novo)
        Route::prefix('monetization')->name('admin.monetization.')->group(function () {
            Route::get('/features', [MonetizationController::class, 'features'])->name('features');
            Route::post('/features', [MonetizationController::class, 'storeFeature'])->name('features.store');
            Route::post('/features/{feature}', [MonetizationController::class, 'updateFeature'])->name('features.update');
            
            Route::get('/limits', [MonetizationController::class, 'limits'])->name('limits');
            Route::post('/limits', [MonetizationController::class, 'storeLimit'])->name('limits.store');
            
            Route::get('/popups', [MonetizationController::class, 'popups'])->name('popups');
            Route::post('/popups', [MonetizationController::class, 'storePopup'])->name('popups.store');
        });

        // Gestão de Cobrança e Créditos (Novo)
        Route::prefix('billing')->name('admin.billing.')->group(function () {
            Route::get('/credits', [\App\Http\Controllers\Admin\BillingController::class, 'index'])->name('credits');
            Route::post('/settings', [\App\Http\Controllers\Admin\BillingController::class, 'updateSettings'])->name('settings.update');
            Route::post('/packages', [\App\Http\Controllers\Admin\BillingController::class, 'storePackage'])->name('packages.store');
            Route::put('/packages/{package}', [\App\Http\Controllers\Admin\BillingController::class, 'updatePackage'])->name('packages.update');
            Route::delete('/packages/{package}', [\App\Http\Controllers\Admin\BillingController::class, 'deletePackage'])->name('packages.delete');
        });

        // Dashboard e Gestão Financeira
        Route::prefix('financial')->name('admin.financial.')->group(function () {
            Route::get('/dashboard', [\App\Http\Controllers\Admin\FinancialDashboardController::class, 'index'])->name('dashboard');
            Route::get('/', [\App\Http\Controllers\Admin\FinancialDashboardController::class, 'management'])->name('management');
            Route::get('/reports', [\App\Http\Controllers\Admin\FinancialDashboardController::class, 'reports'])->name('reports');
            Route::post('/actions/{subscription}/{action}', [\App\Http\Controllers\Admin\FinancialDashboardController::class, 'processAction'])->name('actions');
            
            // Consumo de IA
            Route::prefix('ai-credits')->name('ai-credits.')->group(function () {
                Route::get('/', [\App\Http\Controllers\Admin\AiCreditDashboardController::class, 'index'])->name('dashboard');
                Route::get('/report', [\App\Http\Controllers\Admin\AiCreditDashboardController::class, 'report'])->name('report');
                
                // Monitoramento Técnico do Orquestrador
                Route::get('/orchestrator', [\App\Http\Controllers\Admin\AdminOrchestratorDashboardController::class, 'index'])->name('orchestrator.dashboard');
            });
        });

        // Catálogo de Exercícios e Avisos
        Route::get('/exercises', [AdminAreaController::class, 'catalog'])->name('admin.exercises.catalog');
        Route::post('/exercises/store', [AdminAreaController::class, 'storeExercise'])->name('admin.exercises.store');
        Route::get('/exercises/{exercise}/edit', [AdminAreaController::class, 'editExercise'])->name('admin.exercises.edit');
        Route::post('/exercises/{exercise}/update', [AdminAreaController::class, 'updateExercise'])->name('admin.exercises.update');
        Route::delete('/exercises/{exercise}/delete', [AdminAreaController::class, 'deleteExercise'])->name('admin.exercises.delete');
        Route::get('/muscles/search', [AdminAreaController::class, 'searchMuscles'])->name('admin.muscles.search');
        
        // Gestão de Músculos
        Route::prefix('muscles')->name('admin.muscles.')->group(function () {
            Route::get('/', [App\Http\Controllers\Admin\MuscleController::class, 'index'])->name('index');
            Route::post('/', [App\Http\Controllers\Admin\MuscleController::class, 'store'])->name('store');
            Route::post('/group', [App\Http\Controllers\Admin\MuscleController::class, 'storeGroup'])->name('group.store');
            Route::put('/{muscle}', [App\Http\Controllers\Admin\MuscleController::class, 'update'])->name('update');
            Route::delete('/{muscle}', [App\Http\Controllers\Admin\MuscleController::class, 'destroy'])->name('destroy');
        });
        
        Route::get('/announcements', [AdminAreaController::class, 'announcements'])->name('admin.announcements');
        Route::post('/announcements/store', [AdminAreaController::class, 'storeAnnouncement'])->name('admin.announcements.store');
        Route::post('/announcements/{announcement}/delete', [AdminAreaController::class, 'deleteAnnouncement'])->name('admin.announcements.delete');

        // Gestão de Representantes
        Route::prefix('representatives')->name('admin.representatives.')->group(function () {
            Route::get('/', [RepresentativeAdminController::class, 'index'])->name('index');
            Route::post('/{user}/approve', [RepresentativeAdminController::class, 'approve'])->name('approve');
            Route::post('/{user}/reject', [RepresentativeAdminController::class, 'reject'])->name('reject');
            Route::get('/withdrawals', [RepresentativeAdminController::class, 'withdrawals'])->name('withdrawals');
            Route::post('/withdrawals/{withdrawal}/update', [RepresentativeAdminController::class, 'updateWithdrawal'])->name('withdrawals.update');
        });

        // Monitoramento e Auditoria (LGPD/Erros/Segurança)
        Route::get('/lgpd', [AdminAreaController::class, 'lgpdDashboard'])->name('admin.lgpd.index');
        Route::get('/lgpd/consents', [AdminAreaController::class, 'consents'])->name('admin.lgpd.consents');
        Route::get('/lgpd/incidents', [AdminAreaController::class, 'incidents'])->name('admin.lgpd.incidents');
        Route::post('/lgpd/incidents', [AdminAreaController::class, 'storeIncident'])->name('admin.lgpd.incidents.store');
        Route::get('/security', [AdminAreaController::class, 'security'])->name('admin.security.index');
        Route::post('/security/change-password', [AdminAreaController::class, 'changeAdminPassword'])->name('admin.security.change-password');
        Route::get('/system-errors', [AdminAreaController::class, 'systemErrors'])->name('admin.system-errors');
        Route::post('/system-errors/clear', [AdminAreaController::class, 'clearErrors'])->name('admin.system-errors.clear');

        Route::prefix('bug-surgeon')->name('admin.bug-surgeon.')->group(function () {
            Route::get('/', [BugSurgeonController::class, 'index'])->name('index');
            Route::post('/from-system-error/{systemError}/analyze', [BugSurgeonController::class, 'startAnalysis'])->name('start-analysis');
            Route::post('/from-system-error/{systemError}/ignore', [BugSurgeonController::class, 'ignore'])->name('ignore');
            Route::post('/from-system-error/{systemError}', [BugSurgeonController::class, 'storeFromSystemError'])->name('from-system-error');
            Route::get('/{incident}/summary', [BugSurgeonController::class, 'summary'])->name('summary');
            Route::get('/{incident}/export/authorization', [BugSurgeonController::class, 'exportAuthorization'])->name('export.authorization');
            Route::get('/{incident}/export/session', [BugSurgeonController::class, 'exportSession'])->name('export.session');
            Route::get('/{incident}', [BugSurgeonController::class, 'show'])->name('show');
            Route::post('/{incident}/analysis', [BugSurgeonController::class, 'updateAnalysis'])->name('analysis');
            Route::post('/{incident}/approve-patch', [BugSurgeonController::class, 'approvePatch'])->name('approve-patch');
            Route::post('/{incident}/reject-patch', [BugSurgeonController::class, 'rejectPatch'])->name('reject-patch');
            Route::post('/{incident}/reanalysis', [BugSurgeonController::class, 'requestReanalysis'])->name('reanalysis');
            Route::post('/{incident}/approve-staging', [BugSurgeonController::class, 'approveStaging'])->name('approve-staging');
            Route::post('/{incident}/approve-production', [BugSurgeonController::class, 'approveProduction'])->name('approve-production');
            Route::post('/{incident}/rollback', [BugSurgeonController::class, 'rollback'])->name('rollback');
            Route::post('/{incident}/ci-passed', [BugSurgeonController::class, 'markCiPassed'])->name('ci-passed');
            Route::post('/{incident}/sync-cursor', [BugSurgeonController::class, 'syncCursor'])->name('sync-cursor');
            Route::post('/{incident}/commit', [BugSurgeonController::class, 'recordCommit'])->name('commit');
            Route::get('/{incident}/export/authorization', [BugSurgeonController::class, 'exportAuthorization'])->name('export.authorization');
            Route::get('/{incident}/export/session', [BugSurgeonController::class, 'exportSession'])->name('export.session');
        });
        
        // Configurações Globais e Monitoramento
        Route::get('/settings', [AdminAreaController::class, 'settings'])->name('admin.settings');
        Route::post('/settings', [AdminAreaController::class, 'saveSettings'])->name('admin.settings.store');
        Route::post('/settings/test-email', [AdminAreaController::class, 'testEmail'])->name('admin.settings.test');
        Route::post('/settings/test-ai', [AdminAreaController::class, 'testAi'])->name('admin.settings.test-ai');
        Route::post('/settings/test-whatsapp', [AdminAreaController::class, 'testWhatsApp'])->name('admin.settings.test-whatsapp');
        Route::get('/monitoring', [AdminAreaController::class, 'monitoring'])->name('admin.monitoring');
        Route::get('/ai-monitoring', [AdminAreaController::class, 'aiMonitoring'])->name('admin.ai.monitoring');
        
        // Dashboard Executivo Inteligente
        Route::prefix('executive')->name('admin.executive.')->group(function () {
            Route::get('/', [\App\Http\Controllers\Admin\ExecutiveDashboardController::class, 'index'])->name('dashboard');
            Route::get('/metrics', [\App\Http\Controllers\Admin\ExecutiveDashboardController::class, 'metrics'])->name('metrics');
        });

        // Inteligência Artificial Administrativa (Retenção)
        Route::prefix('ai-intelligence')->name('admin.ai-intelligence.')->group(function () {
            Route::get('/', [\App\Http\Controllers\Admin\AdminAiIntelligenceController::class, 'index'])->name('dashboard');
            Route::post('/recover', [\App\Http\Controllers\Admin\AdminAiIntelligenceController::class, 'recoverPatient'])->name('recover');
        });
        
        // Controle Operacional, Resiliência e Manutenção
        Route::prefix('operations')->name('admin.operations.')->group(function () {
            Route::get('/', [\App\Http\Controllers\Admin\OperationsDashboardController::class, 'index'])->name('index');
            Route::post('/update', [\App\Http\Controllers\Admin\OperationsDashboardController::class, 'update'])->name('update');
            Route::post('/restart-workers', [\App\Http\Controllers\Admin\OperationsDashboardController::class, 'restartWorkers'])->name('restart-workers');
            Route::post('/clear-queue', [\App\Http\Controllers\Admin\OperationsDashboardController::class, 'clearQueue'])->name('clear-queue');
            Route::post('/retry-failed', [\App\Http\Controllers\Admin\OperationsDashboardController::class, 'retryFailed'])->name('retry-failed');
            Route::post('/flush-failed', [\App\Http\Controllers\Admin\OperationsDashboardController::class, 'flushFailed'])->name('flush-failed');
        });
        
        // Gestor de Tarefas (Kanban)
        Route::prefix('kanban')->name('admin.kanban.')->group(function () {
            Route::get('/', [\App\Http\Controllers\Admin\KanbanController::class, 'index'])->name('index');
            Route::post('/', [\App\Http\Controllers\Admin\KanbanController::class, 'store'])->name('store');
            Route::post('/{task}/status', [\App\Http\Controllers\Admin\KanbanController::class, 'updateStatus'])->name('update-status');
            Route::put('/{task}', [\App\Http\Controllers\Admin\KanbanController::class, 'update'])->name('update');
            Route::delete('/{task}', [\App\Http\Controllers\Admin\KanbanController::class, 'destroy'])->name('destroy');
        });
        
        // Deploy & versões
        Route::prefix('deploy')->name('admin.deploy.')->group(function () {
            Route::get('/', [DeployReleaseController::class, 'index'])->name('index');
            Route::post('/', [DeployReleaseController::class, 'store'])->name('store');
            Route::patch('/{deployRelease}/homolog', [DeployReleaseController::class, 'updateHomolog'])->name('homolog');
        });

        // Gestão de Backups
        Route::prefix('backups')->name('admin.backups.')->group(function () {
            Route::get('/', [BackupController::class, 'index'])->name('index');
            Route::post('/create', [BackupController::class, 'create'])->name('create');
            Route::get('/download/{disk}/{fileName}', [BackupController::class, 'download'])->name('download');
            Route::delete('/{disk}/{fileName}', [BackupController::class, 'delete'])->name('delete');
            Route::post('/restore', [BackupController::class, 'restore'])->name('restore');
            
            // Backup por Empresa (Tenant)
            Route::prefix('tenant/{companyId}')->name('tenant.')->group(function () {
                Route::get('/', [TenantBackupController::class, 'index'])->name('index');
                Route::post('/create', [TenantBackupController::class, 'create'])->name('create');
                Route::get('/download/{fileName}', [TenantBackupController::class, 'download'])->name('download');
                Route::delete('/{fileName}', [TenantBackupController::class, 'delete'])->name('delete');
                Route::post('/restore', [TenantBackupController::class, 'restore'])->name('restore');
            });
        });
        
        // Exportação
        Route::get('/export/users', [AdminAreaController::class, 'exportUsersCsv'])->name('admin.export.users');
        Route::get('/export/payments', [AdminAreaController::class, 'exportPaymentsCsv'])->name('admin.export.payments');

        // OmniChannel Agent Panel
        Route::prefix('omnichannel')->group(function () {
            Route::get('/', fn() => view('admin.omnichannel'))->name('admin.omnichannel');
            Route::get('/bots', [OmniChatController::class, 'bots'])->name('admin.omnichannel.bots');
            Route::post('/bots', [OmniChatController::class, 'storeBot'])->name('admin.omnichannel.bots.store');
            Route::put('/bots/{bot}', [OmniChatController::class, 'updateBot'])->name('admin.omnichannel.bots.update');
            Route::delete('/bots/{bot}', [OmniChatController::class, 'destroyBot'])->name('admin.omnichannel.bots.destroy');

            // Gestão de Passos (Steps)
            Route::post('/bots/{bot}/steps', [OmniChatController::class, 'storeStep'])->name('admin.omnichannel.steps.store');
            Route::put('/steps/{step}', [OmniChatController::class, 'updateStep'])->name('admin.omnichannel.steps.update');
            Route::delete('/steps/{step}', [OmniChatController::class, 'destroyStep'])->name('admin.omnichannel.steps.destroy');

            // Gestão de Opções (Options)
            Route::post('/steps/{step}/options', [OmniChatController::class, 'storeOption'])->name('admin.omnichannel.options.store');
            Route::delete('/options/{option}', [OmniChatController::class, 'destroyOption'])->name('admin.omnichannel.options.destroy');
            Route::prefix('api')->group(function () {
                Route::get('/conversations', [OmniChatController::class, 'activeConversations'])->name('omni.conversations');
                Route::get('/conversations/{id}/messages', [OmniChatController::class, 'getHistory'])->name('omni.messages');
                Route::post('/conversations/{id}/reply', [OmniChatController::class, 'agentReply'])->name('omni.reply');
            });
        });

        Route::prefix('api-integrations')->name('admin.api-integrations.')->group(function () {
            Route::get('/', [ApiIntegrationController::class, 'index'])->name('index');
            Route::get('/create', [ApiIntegrationController::class, 'create'])->name('create');
            Route::post('/store', [ApiIntegrationController::class, 'store'])->name('store');
            Route::get('/{apiIntegration}/edit', [ApiIntegrationController::class, 'edit'])->name('edit');
            Route::post('/{apiIntegration}/update', [ApiIntegrationController::class, 'update'])->name('update');
            Route::delete('/{apiIntegration}', [ApiIntegrationController::class, 'destroy'])->name('destroy');
            Route::post('/{apiIntegration}/test', [ApiIntegrationController::class, 'testConnection'])->name('test');
            Route::post('/{apiIntegration}/toggle-status', [ApiIntegrationController::class, 'toggleStatus'])->name('toggle-status');
        });

        // Gestão de Cupons
        Route::prefix('coupons')->name('admin.coupons.')->group(function () {
            Route::get('/', [AdminCouponController::class, 'index'])->name('index');
            Route::post('/{coupon}/approve', [AdminCouponController::class, 'approve'])->name('approve');
            Route::post('/{coupon}/reject', [AdminCouponController::class, 'reject'])->name('reject');
        });

        // PDF Suite, Gerador e Histórico
        Route::get('/pdf-suite', [PdfSuiteController::class, 'index'])->name('admin.pdf-suite.index');
        
        Route::get('/pdf-documents/generate', [PdfDocumentGeneratorController::class, 'create'])->name('admin.pdf-documents.generate');
        Route::post('/pdf-documents/preview', [PdfDocumentGeneratorController::class, 'preview'])->name('admin.pdf-documents.preview');
        Route::post('/pdf-documents/download', [PdfDocumentGeneratorController::class, 'download'])->name('admin.pdf-documents.download');
        
        Route::get('/pdf-historico', [HistoricoPdfController::class, 'index'])->name('admin.pdf-historico.index');
        Route::get('/pdf-historico/{historicoPdf}/download', [HistoricoPdfController::class, 'download'])->name('admin.pdf-historico.download');
        Route::post('/pdf-historico/{historicoPdf}/cancel', [HistoricoPdfController::class, 'cancel'])->name('admin.pdf-historico.cancel');
        Route::post('/pdf-historico/{historicoPdf}/resend', [HistoricoPdfController::class, 'resend'])->name('admin.pdf-historico.resend');

        // Academy Companies (Contexto PDF)
        Route::prefix('pdf-companies')->name('admin.pdf-companies.')->group(function () {
            Route::get('/', [AcademyCompanyController::class, 'index'])->name('index');
            Route::get('/create', [AcademyCompanyController::class, 'create'])->name('create');
            Route::post('/store', [AcademyCompanyController::class, 'store'])->name('store');
            Route::get('/{academyCompany}/edit', [AcademyCompanyController::class, 'edit'])->name('edit');
            Route::post('/{academyCompany}/update', [AcademyCompanyController::class, 'update'])->name('update');
            Route::post('/{academyCompany}/unit', [AcademyCompanyController::class, 'storeUnit'])->name('units.store');
        });

        // Impersonação de Clínica (Suporte/Manutenção)
        Route::prefix('impersonate-clinic')->name('admin.impersonate-clinic.')->group(function () {
            Route::get('/{company}/start', [\App\Http\Controllers\Admin\AdminClinicImpersonationController::class, 'start'])->name('start');
            Route::post('/{company}/start', [\App\Http\Controllers\Admin\AdminClinicImpersonationController::class, 'store'])->name('store');
            Route::post('/stop', [\App\Http\Controllers\Admin\AdminClinicImpersonationController::class, 'stop'])->name('stop');
        });

        // Implantação de Clínica (Wizard)
        Route::prefix('clinic-implantation')->name('admin.clinic-onboarding.')->group(function () {
            Route::get('/{company?}', [\App\Http\Controllers\Admin\ClinicImplantationController::class, 'index'])->name('index');
            Route::get('/{company}/step/{step}', [\App\Http\Controllers\Admin\ClinicImplantationController::class, 'showStep'])->name('step');
            Route::post('/{company}/step/{step}', [\App\Http\Controllers\Admin\ClinicImplantationController::class, 'saveStep'])->name('step.save');
        });

        Route::middleware('permission:pdf.templates.manage')->prefix('pdf-templates')->name('admin.pdf-templates.')->group(function () {
            Route::get('/', [PdfTemplateController::class, 'index'])->name('index');
            Route::get('/logs', [PdfGenerationLogController::class, 'index'])->name('logs');
            Route::get('/create', [PdfTemplateController::class, 'create'])->name('create');
            Route::post('/store', [PdfTemplateController::class, 'store'])->name('store');
            Route::get('/{pdfTemplate}/edit', [PdfTemplateController::class, 'edit'])->name('edit');
            Route::post('/{pdfTemplate}/update', [PdfTemplateController::class, 'update'])->name('update');
        });

        // Gestão de Propostas e CRM (Vendas)
        Route::get('/commercial', [CommercialDashboardController::class, 'index'])->name('admin.commercial.dashboard');
        Route::prefix('proposals')->name('admin.proposals.')->group(function () {
            Route::get('/', [CommercialProposalController::class, 'index'])->name('index');
            Route::get('/create', [CommercialProposalController::class, 'create'])->name('create');
            Route::post('/store', [CommercialProposalController::class, 'store'])->name('store');
            Route::get('/{proposal}', [CommercialProposalController::class, 'show'])->name('show');
            Route::get('/{proposal}/edit', [CommercialProposalController::class, 'edit'])->name('edit');
            Route::post('/{proposal}/update', [CommercialProposalController::class, 'update'])->name('update');
            Route::delete('/{proposal}', [CommercialProposalController::class, 'destroy'])->name('destroy');
            Route::post('/{proposal}/send', [CommercialProposalController::class, 'send'])->name('send');
        });
        
        Route::prefix('leads')->name('admin.leads.')->group(function () {
            Route::get('/', [LeadController::class, 'index'])->name('index');
            Route::get('/funnel', [LeadController::class, 'funnel'])->name('funnel');
            Route::get('/create', [LeadController::class, 'create'])->name('create');
            Route::post('/store', [LeadController::class, 'store'])->name('store');
            Route::get('/{lead}', [LeadController::class, 'show'])->name('show');
            Route::get('/{lead}/edit', [LeadController::class, 'edit'])->name('edit');
            Route::post('/{lead}/update', [LeadController::class, 'update'])->name('update');
            Route::delete('/{lead}', [LeadController::class, 'destroy'])->name('destroy');
            Route::post('/{lead}/status', [LeadController::class, 'updateStatus'])->name('update-status');
            Route::post('/{lead}/interaction', [LeadController::class, 'storeInteraction'])->name('interaction.store');
            Route::post('/{lead}/demo', [LeadController::class, 'generateDemo'])->name('demo.generate');
        });

        // Metas e Performance
        Route::prefix('goals')->name('admin.goals.')->group(function () {
            Route::get('/', [GoalController::class, 'index'])->name('index');
            Route::post('/', [GoalController::class, 'store'])->name('store');
            Route::delete('/{goal}', [GoalController::class, 'destroy'])->name('destroy');
        });

        // Customer Success & Suporte
        Route::prefix('cs')->name('admin.cs.')->group(function () {
            Route::get('/', [CustomerSuccessController::class, 'index'])->name('index');
            Route::get('/retention', [CustomerSuccessController::class, 'retention'])->name('retention');
        });
        Route::prefix('support')->name('admin.support.')->group(function () {
            Route::get('/', [SupportTicketController::class, 'index'])->name('index');
            Route::get('/{ticket}', [SupportTicketController::class, 'show'])->name('show');
            Route::post('/{ticket}/reply', [SupportTicketController::class, 'reply'])->name('reply');
        });

        // Base de Conhecimento (Help Center)
        Route::prefix('kb')->name('admin.kb.')->group(function () {
            Route::get('/', [KnowledgeBaseController::class, 'index'])->name('index');
            Route::get('/create', [KnowledgeBaseController::class, 'create'])->name('create');
            Route::post('/', [KnowledgeBaseController::class, 'store'])->name('store');
            Route::get('/{knowledgeArticle}/edit', [KnowledgeBaseController::class, 'edit'])->name('edit');
            Route::put('/{knowledgeArticle}', [KnowledgeBaseController::class, 'update'])->name('update');
            Route::delete('/{knowledgeArticle}', [KnowledgeBaseController::class, 'destroy'])->name('destroy');
            
            // Categorias
            Route::post('/category', [KnowledgeBaseController::class, 'storeCategory'])->name('category.store');
            Route::put('/category/{category}', [KnowledgeBaseController::class, 'updateCategory'])->name('category.update');
            Route::delete('/category/{category}', [KnowledgeBaseController::class, 'destroyCategory'])->name('category.destroy');
        });

        // Gestão da Academia (Treinamento)
        Route::prefix('training')->name('admin.training.')->group(function () {
            Route::get('/', [TrainingController::class, 'index'])->name('index');
            Route::post('/modules', [TrainingController::class, 'storeModule'])->name('modules.store');
            Route::post('/lessons', [TrainingController::class, 'storeLesson'])->name('lessons.store');
            Route::post('/lessons/{lesson}/update', [TrainingController::class, 'updateLesson'])->name('lessons.update');
            Route::delete('/modules/{module}', [TrainingController::class, 'destroyModule'])->name('modules.destroy');
            Route::delete('/lessons/{lesson}', [TrainingController::class, 'destroyLesson'])->name('lessons.destroy');
        });

        // Gestão de Especialidades
        Route::prefix('especialidades')->name('admin.especialidades.')->group(function () {
            Route::get('/', [EspecialidadeController::class, 'index'])->name('index');
            Route::post('/', [EspecialidadeController::class, 'store'])->name('store');
            Route::get('/template', [EspecialidadeController::class, 'downloadTemplate'])->name('template');
            Route::get('/export', [EspecialidadeController::class, 'export'])->name('export');
            Route::post('/import', [EspecialidadeController::class, 'import'])->name('import');
            Route::get('/{especialidade}/edit', [EspecialidadeController::class, 'edit'])->name('edit');
            Route::post('/{especialidade}/update', [EspecialidadeController::class, 'update'])->name('update');
            Route::post('/{especialidade}/toggle-status', [EspecialidadeController::class, 'toggleStatus'])->name('toggle-status');
            Route::delete('/{especialidade}', [EspecialidadeController::class, 'destroy'])->name('destroy');
        });

        // Gestão de Suplementos (Catálogo Global)
        Route::prefix('supplements')->name('admin.supplements.')->group(function () {
            Route::get('/', [App\Http\Controllers\Admin\SupplementController::class, 'index'])->name('index');
            Route::post('/', [App\Http\Controllers\Admin\SupplementController::class, 'store'])->name('store');
            Route::put('/{supplement}', [App\Http\Controllers\Admin\SupplementController::class, 'update'])->name('update');
            Route::post('/{supplement}/toggle-status', [App\Http\Controllers\Admin\SupplementController::class, 'toggleStatus'])->name('toggle-status');
            Route::delete('/{supplement}', [App\Http\Controllers\Admin\SupplementController::class, 'destroy'])->name('destroy');
        });

        Route::prefix('shop')->name('admin.shop.')->group(function () {
            Route::get('/products', [\App\Http\Controllers\Admin\ShopCatalogAdminController::class, 'index'])->name('products.index');
            Route::get('/products/create', [\App\Http\Controllers\Admin\ShopCatalogAdminController::class, 'create'])->name('products.create');
            Route::post('/products', [\App\Http\Controllers\Admin\ShopCatalogAdminController::class, 'store'])->name('products.store');
            Route::get('/products/{shopProduct:id}/edit', [\App\Http\Controllers\Admin\ShopCatalogAdminController::class, 'edit'])->name('products.edit');
            Route::put('/products/{shopProduct:id}', [\App\Http\Controllers\Admin\ShopCatalogAdminController::class, 'update'])->name('products.update');
            Route::post('/products/{shopProduct:id}/variants', [\App\Http\Controllers\Admin\ShopProductVariantController::class, 'store'])->name('variants.store');
            Route::put('/variants/{shopProductVariant}', [\App\Http\Controllers\Admin\ShopProductVariantController::class, 'update'])->name('variants.update');
            Route::post('/variants/{shopProductVariant}/toggle', [\App\Http\Controllers\Admin\ShopProductVariantController::class, 'toggle'])->name('variants.toggle');
            Route::get('/orders', [\App\Http\Controllers\Admin\ShopOrderAdminController::class, 'index'])->name('orders.index');
            Route::get('/orders/{shopOrder}', [\App\Http\Controllers\Admin\ShopOrderAdminController::class, 'show'])->name('orders.show');
            Route::put('/orders/{shopOrder}', [\App\Http\Controllers\Admin\ShopOrderAdminController::class, 'update'])->name('orders.update');
            Route::get('/shipping', [\App\Http\Controllers\Admin\ShopShippingAdminController::class, 'index'])->name('shipping.index');
            Route::post('/shipping', [\App\Http\Controllers\Admin\ShopShippingAdminController::class, 'store'])->name('shipping.store');
            Route::put('/shipping/{shopShippingMethod}', [\App\Http\Controllers\Admin\ShopShippingAdminController::class, 'update'])->name('shipping.update');
        });

        // Gestão de Clínica (Para Gestores e Admin)
        Route::prefix('clinic')->name('admin.clinic.')->group(function () {
            Route::get('/settings', [\App\Http\Controllers\Clinic\ClinicManagementController::class, 'index'])->name('settings');
            Route::post('/settings', [\App\Http\Controllers\Clinic\ClinicManagementController::class, 'updateBranding'])->name('settings.update');
            Route::get('/billing', [\App\Http\Controllers\Clinic\BillingController::class, 'index'])->name('billing');
            
            // Protocolos Padrão da Clínica
            Route::resource('protocols', \App\Http\Controllers\Clinic\ProtocolController::class);
        });

        // Importação em Massa
        Route::prefix('import')->name('admin.import.')->group(function () {
            Route::get('/template/{module}', [BulkImportController::class, 'downloadTemplate'])->name('template');
            Route::post('/{module}', [BulkImportController::class, 'import'])->name('submit');
        });

        // Novo Sistema de Cadastros Estruturados
        Route::prefix('registrations')->name('admin.registrations.')->group(function () {
            Route::get('/menu', [\App\Http\Controllers\Admin\RegistrationController::class, 'index'])->name('index');
            
            // Profissional Único
            Route::get('/professional-unico', [\App\Http\Controllers\Admin\RegistrationController::class, 'createProfessionalUnico'])->name('professional-unico');
            Route::post('/professional-unico', [\App\Http\Controllers\Admin\RegistrationController::class, 'storeProfessionalUnico'])->name('professional-unico.store');
            
            // Profissional Clínica
            Route::get('/professional-clinica', [\App\Http\Controllers\Admin\RegistrationController::class, 'createProfessionalClinica'])->name('professional-clinica');
            Route::post('/professional-clinica', [\App\Http\Controllers\Admin\RegistrationController::class, 'storeProfessionalClinica'])->name('professional-clinica.store');
            
            // Funcionário Clínica
            Route::get('/funcionario-clinica', [\App\Http\Controllers\Admin\RegistrationController::class, 'createFuncionarioClinica'])->name('funcionario-clinica');
            Route::post('/funcionario-clinica', [\App\Http\Controllers\Admin\RegistrationController::class, 'storeFuncionarioClinica'])->name('funcionario-clinica.store');
            
            // Paciente Profissional Único
            Route::get('/paciente-profissional', [\App\Http\Controllers\Admin\RegistrationController::class, 'createPacienteProfissional'])->name('paciente-profissional');
            Route::post('/paciente-profissional', [\App\Http\Controllers\Admin\RegistrationController::class, 'storePacienteProfissional'])->name('paciente-profissional.store');
            
            // Paciente Clínica
            Route::get('/paciente-clinica', [\App\Http\Controllers\Admin\RegistrationController::class, 'createPacienteClinica'])->name('paciente-clinica');
            Route::post('/paciente-clinica', [\App\Http\Controllers\Admin\RegistrationController::class, 'storePacienteClinica'])->name('paciente-clinica.store');

            // Funcionalidade de Vínculo de Profissionais a Paciente
            Route::get('/paciente/{user}/vincular', [\App\Http\Controllers\Admin\RegistrationController::class, 'vincularProfissional'])->name('paciente.vincular');
            Route::post('/paciente/{user}/vincular', [\App\Http\Controllers\Admin\RegistrationController::class, 'storeVinculo'])->name('paciente.vincular.store');
            Route::delete('/paciente/{user}/vincular/{professional}', [\App\Http\Controllers\Admin\RegistrationController::class, 'removeVinculo'])->name('paciente.vincular.remove');
        });

        // Marketing
        Route::prefix('marketing')->name('admin.marketing.')->group(function () {
            // Legado (opcional manter por compatibilidade se necessário, mas aqui vou expandir)
            Route::get('/app-banner', [AppBannerController::class, 'index'])->name('app-banner.index');
            Route::post('/app-banner', [AppBannerController::class, 'update'])->name('app-banner.update');
            Route::get('/app-banner/leads', [AppBannerController::class, 'leads'])->name('app-banner.leads');

            // Novo Sistema de Banners
            Route::prefix('banners')->name('banners.')->group(function () {
                Route::get('/', [\App\Http\Controllers\Admin\MarketingBannerController::class, 'index'])->name('index');
                Route::get('/create', [\App\Http\Controllers\Admin\MarketingBannerController::class, 'create'])->name('create');
                Route::post('/', [\App\Http\Controllers\Admin\MarketingBannerController::class, 'store'])->name('store');
                Route::get('/{banner}/edit', [\App\Http\Controllers\Admin\MarketingBannerController::class, 'edit'])->name('edit');
                Route::post('/{banner}/update', [\App\Http\Controllers\Admin\MarketingBannerController::class, 'update'])->name('update');
                Route::delete('/{banner}', [\App\Http\Controllers\Admin\MarketingBannerController::class, 'destroy'])->name('destroy');
                Route::post('/{banner}/toggle', [\App\Http\Controllers\Admin\MarketingBannerController::class, 'toggleStatus'])->name('toggle');
            });
        });

        // Moderação da Comunidade
        Route::prefix('community')->name('admin.community.')->group(function () {
            Route::get('/', [CommunityModerationController::class, 'index'])->name('index');
            Route::post('/post/{post}/status', [CommunityModerationController::class, 'updatePostStatus'])->name('post.status');
            Route::post('/report/{report}/resolve', [CommunityModerationController::class, 'resolveReport'])->name('report.resolve');
            Route::post('/sticker', [CommunityModerationController::class, 'storeSticker'])->name('sticker.store');
        });

        // Configuration Center (Módulo Avançado)
        Route::prefix('configuration-center')->name('admin.configuration-center.')
            ->middleware('permission:configuration-center.access')
            ->group(function () {
            Route::get('/', [DashboardController::class, 'index'])->name('dashboard');
            
            // Gestão de Entidades
            Route::get('entities/discovery', [EntityController::class, 'discovery'])->name('entities.discovery');
            Route::post('entities/auto-register', [EntityController::class, 'autoRegister'])->name('entities.auto-register');
            Route::resource('entities', EntityController::class);
            Route::resource('entities.fields', FieldController::class)->shallow();

            // Auditoria e Versões
            Route::get('/audit', [AuditController::class, 'index'])->name('audit.index');
            Route::get('/audit/{id}', [AuditController::class, 'show'])->name('audit.show');
            Route::get('/audit/versions/{entityType}/{entityId}', [AuditController::class, 'versions'])->name('audit.versions');

            // CRUD Dinâmico (Deve ser o último para não conflitar com rotas fixas)
            Route::get('/{entity}', [DynamicCrudController::class, 'index'])->name('crud.index');
            Route::get('/{entity}/create', [DynamicCrudController::class, 'create'])->name('crud.create');
            Route::post('/{entity}', [DynamicCrudController::class, 'store'])->name('crud.store');
            Route::get('/{entity}/{id}/edit', [DynamicCrudController::class, 'edit'])->name('crud.edit');
            Route::put('/{entity}/{id}', [DynamicCrudController::class, 'update'])->name('crud.update');
            Route::delete('/{entity}/{id}', [DynamicCrudController::class, 'destroy'])->name('crud.destroy');
            Route::post('/{entity}/{id}/restore', [DynamicCrudController::class, 'restore'])->name('crud.restore');
        });
    });
});
