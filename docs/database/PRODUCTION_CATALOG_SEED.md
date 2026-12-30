# ProductionCatalogSeeder — catálogo estrutural

Execução **manual** após `php artisan migrate --force`. Não roda no deploy automático.

## Comando

```bash
php artisan app:catalog:seed --dry-run   # relatório
php artisan app:catalog:seed --force     # produção (exige --force se APP_ENV=production)
```

## Seeders incluídos

| Seeder | Conteúdo |
|--------|----------|
| `RolesAndPermissionsSeeder` | RBAC base |
| `PlanSeeder` | Planos por `code` (comercial preservado em reexecução) |
| `AiGovernanceSeeder` | Agentes e rotas IA |
| `AppFeatureSeeder` / `AiFeatureCostSeeder` | Funcionalidades e custos de crédito |
| `WorkoutImportFeatureSeeder` | Feature flags importação |
| `MuscleSeeder` / `ExerciseCatalogSeeder` | Grupos musculares e exercícios sistema |
| `NutrientSeeder` | Macros e micronutrientes |
| `EspecialidadeSeeder` | Especialidades profissionais |
| `ActiveRestRoutineSeeder` | Descanso ativo |
| `MenuSeeder` / `AdminPortalMenusSeeder` | Menús estruturais |
| `ConfigurationCenterSeeder` | Metamodelo do Centro de Configuração (campos novos apenas) |

## Campo `equipment` (exercícios)

Sem tabela dedicada: string em `exercises_catalog.equipment`. Valores canônicos do seed em `App\Support\Catalog\ExerciseEquipmentValues` (Barra, Halteres, Máquina, Polia, …). Exercícios personalizados podem usar texto livre; filtros usam `LIKE` (`SearchController`, API de planos). **Evolução futura:** tabela normalizada + FK opcional — não bloqueia deploy atual.

## Explicitamente excluído

- `AcademyCompanySeeder`, `MasterUserSeeder`, `DatabaseSeeder`
- `TrainingDemoSeeder`, `TenantSecurityTestSeeder`, `TestEnvironmentSeeder`
- `ProgressionModuleSeeder`, `StudentProfileTestSeeder`
- `CommunitySeeder`, `ClinicSeeder` (demo QA — `APP_ENV` local/staging/testing apenas)

## Reclassificação financeira (pós-migration)

```bash
php artisan finance:reclassify-payments              # dry-run
php artisan finance:reclassify-payments --apply       # persiste
php artisan finance:reclassify-payments --from=2025-01-01 --company=1 --webhooks
```

## Homologação (staging)

`HomologCatalogSeeder` = catálogo acima + empresa modelo + master + deploy homolog pendente.

`DatabaseSeeder` = `HomologCatalogSeeder` + `TrainingDemoSeeder` (somente `APP_ENV` local/staging/testing).