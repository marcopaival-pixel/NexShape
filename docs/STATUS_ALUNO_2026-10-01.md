# Status funcional — Área do Aluno (NexShape)

**Data:** 2026-10-01 (atualizado 2026-10-02)  
**Versão do relatório:** 1.1  
**Escopo:** Perfil **Aluno** (`role: aluno`) — Web (Laravel) + Android (Kotlin/Compose)  
**Base:** Homologação executada em 2026-10-01 + correções Fase 1 aplicadas em 2026-10-02  

**Legenda de status**

| Código | Significado |
|--------|-------------|
| **OK** | Implementado e validado (teste API, PHPUnit ou fluxo manual) |
| **RESS** | Ativo com ressalvas (Premium, créditos IA, MP, SMTP ou config externa) |
| **PAR** | Parcial (só uma plataforma, UI incompleta ou fluxo E2E não fechado) |
| **NAO** | Inativo, stub ou não implementado |
| **NT** | Não testado nesta homologação |

---

## Resumo executivo

| Plataforma | Cobertura estimada | Veredito |
|------------|-------------------|----------|
| **Web (Aluno)** | ~85% funcional | APTO COM RESSALVAS |
| **Android (Aluno)** | ~82% paridade com Web | APTO COM RESSALVAS |
| **API v1 (compartilhada)** | Núcleo estável | OK com gaps pontuais |

**Bloqueadores removidos (2026-10-01):** bypass Premium via role `paciente`, HTTP 500 em Descanso Ativo, cadastro web inseguro, checkout Free Android, Open Food Facts na API, feature `create_workout` no plano Free.

**Fase 1 — ativação Android (2026-10-02):** concluída (créditos IA no Perfil, suplementos, grupos, reações comunidade, PDF avaliação, hidratação settings/relatórios, reset senha in-app, contexto paciente + agenda/documentos).

**Fase 0 — configuração externa:** **postergada** (fazer posteriormente). Não bloqueia homologação dos fluxos que não dependem de gateway/IA/e-mail.

---

## Roadmap de ativação (Aluno)

| Fase | Escopo | Status | Quando |
|------|--------|--------|--------|
| **Fase 0** | Config `.env`: Mercado Pago, OpenAI, Google OAuth, SMTP | **Postergada** | Antes do go-live comercial (pagamentos, IA E2E, login Google, e-mail) |
| **Fase 1** | Paridade Android: créditos IA, suplementos, grupos, reações, PDF, hidratação avançada, reset in-app, portal paciente | **Concluída** | 2026-10-02 |
| **Fase 2+** | Shopping real, gráficos progressão, health metrics, KB, ocultar stub Shopping | Pendente | Após Fase 0 ou conforme prioridade de produto |

### Fase 0 — postergada (detalhe)

Itens **fora do escopo de homologação imediata**; retomar quando houver credenciais:

| Item | Variáveis / dependência | Impacto enquanto pendente |
|------|-------------------------|---------------------------|
| Mercado Pago | `MP_ACCESS_TOKEN`, `MP_WEBHOOK_SECRET`, `APP_PUBLIC_URL` | Checkout Premium e compra créditos IA ficam **RESS** (UI existe; pagamento real não testado) |
| OpenAI | `OPENAI_API_KEY` | Chat IA, import foto, análise nutrição ficam **RESS** |
| Google OAuth | credenciais Google | Login social **NT** |
| SMTP | mail driver + host | Verificação e-mail e link reset por e-mail **RESS** (reset in-app via deep link **OK**) |

### Fase 1 — concluída (detalhe)

| # | Entrega | Android | API |
|---|---------|---------|-----|
| 1 | Compra créditos IA (Perfil) | `AiCreditsSection.kt` | `GET/POST /ai/credits/packages`, `/checkout` |
| 2 | Contexto paciente + agenda/docs | `PacienteShell.kt`, `PacienteAgendaScreen`, `PacienteDocumentosScreen` | Header `X-Active-Context-ID` |
| 3 | Suplementos / Smart Stacks | `SupplementsScreen.kt` | `/student/supplements`, `/log` |
| 4 | Grupos de comunicação | `CommunicationGroupsScreen.kt` | `/student/communication-groups` |
| 5 | Reações comunidade | `CommunityScreen.kt` | `POST /community/react/{type}/{id}` |
| 6 | PDF avaliação | `ExamsMeasuresScreen.kt` | `/student/assessments/{id}/pdf` |
| 7 | Hidratação settings/relatórios | `HydrationScreen.kt` | `POST /hydration/settings`, `GET /hydration/reports` |
| 8 | Reset senha in-app | `ResetPasswordDeepLink`, dialog login | `POST /auth/reset-password` |

**Homologável agora (sem Fase 0):** treino, nutrição manual, Open Food Facts, hidratação, suplementos, grupos, comunidade (posts/reações), documentos, PDF avaliação, portal paciente, plano Free, descanso ativo, perfil, reset via deep link.

---

## Matriz principal

| # | Funcionalidade | Web | Android | Status | Bloqueio / observação | Evidência |
|---|----------------|-----|---------|--------|----------------------|-----------|
| **Autenticação e conta** |
| 1 | Login e-mail/senha | OK | OK | OK | — | `POST /api/v1/auth/token` 200 |
| 2 | Cadastro completo (CPF, termos, perfil) | OK | RESS | OK | Mobile exige `accepted_terms`; e-mail verification depende SMTP | `RegisterController`, `MobileAuthController` |
| 3 | Login Google | RESS | RESS | NT | Requer credenciais Google OAuth | Não testado E2E |
| 4 | Recuperação / reset senha | RESS | OK | PAR | Android: forgot + reset in-app (`nexshape://reset-password`); e-mail depende SMTP (Fase 0) | API `/auth/forgot-password`, `/auth/reset-password` |
| 5 | Confirmação de e-mail | RESS | RESS | NT | `verificacao_email_ativa` + SMTP | Config `SystemSetting` |
| 6 | Logout / revogar token | OK | OK | OK | — | PHPUnit + API |
| 7 | Sessão / timeout (60 min Web) | RESS | PAR | NT | Android: refresh token; Web: middleware sessão | Não testado temporal |
| 8 | Troca de papel Aluno ↔ Paciente | OK | RESS | PAR | Dashboard paciente API exige `X-Active-Context-ID` | Teste 400 sem contexto |
| 9 | Perfil / edição de dados | OK | OK | OK | — | `GET/PATCH /api/v1/me` |
| 10 | Onboarding (8 passos Web) | OK | PAR | OK | Android: register + `POST /onboarding/profile` | Paridade simplificada |
| **Planos e monetização** |
| 11 | Plano Free — visualizar limites | OK | OK | OK | max_workouts=3, create_workout habilitado | `PlanSeeder` + migration |
| 12 | Plano Premium — gates | OK | OK | OK | Middleware `premium` corrigido (sem bypass paciente) | `CheckPremiumAccess.php` |
| 13 | Listar planos (Free R$0 / Premium R$29,90) | OK | OK | OK | — | `GET /api/v1/subscriptions/plans` |
| 14 | Assinatura atual | OK | OK | OK | — | `GET /api/v1/subscriptions/current` |
| 15 | Ativar plano Free | OK | OK | OK | Retorna `status: activated` | Validado pós-correção |
| 16 | Checkout Premium (PIX/cartão) | RESS | RESS | NT | Requer `MP_ACCESS_TOKEN`, webhook, `APP_PUBLIC_URL` | Código OK; sandbox não executado |
| 17 | Webhook MP → ativar Premium | RESS | RESS | NT | `MP_WEBHOOK_SECRET` obrigatório em prod | Idempotência créditos: PHPUnit OK |
| 18 | Cancelamento / downgrade Free | RESS | RESS | PAR | API cancel existe; E2E não testado | `POST /subscriptions/cancel` |
| 19 | Compra de créditos IA | RESS | OK | RESS | UI Android no Perfil; pagamento real depende MP (Fase 0) | `/ai/credits/packages`, `/checkout` |
| 20 | Consultar saldo créditos IA | OK | OK | OK | Free=10, Premium=1000 (seed) | `GET /api/v1/ai/credits` |
| **Treino** |
| 21 | Listar fichas (próprias + prescritas) | OK | OK | OK | — | Aluno vinculado: ficha profissional OK |
| 22 | Criar ficha própria (Free, até 3) | OK | OK | OK | Requer `create_workout` + limite | `can_create_own_workout: true` pós-fix |
| 23 | Criar ficha (Premium, até 20) | RESS | RESS | PAR | Payload exercícios complexo; POST 422 em teste rápido | Premium meta OK |
| 24 | Editar / excluir ficha | OK | OK | NT | Policy ownership OK | PHPUnit IDOR |
| 25 | Executar treino / sessões / RPE | OK | OK | NT | — | API `/workout-sessions/*` |
| 26 | Sync offline treino | NAO | OK | OK | Android-only | `OfflineSyncWorker` |
| 27 | Catálogo de exercícios | OK | OK | NT | — | `/exercise-catalog` |
| 28 | Importar treino por foto (IA) | RESS | RESS | NT | OpenAI + ~50 créditos; idempotência OK em teste | `AiCreditSecurityTest` |
| 29 | Importação multi-foto (orquestrada) | RESS | RESS | NT | Android wizard; OpenAI | Código presente |
| 30 | Gráficos progressão de carga | OK | NAO | PAR | Só Web `/progression/charts` | Sem tela Android |
| 31 | PDF da ficha | OK | NAO | PAR | — | Não implementado no app |
| **Nutrição** |
| 32 | Diário alimentar (CRUD manual) | OK | OK | OK | Persistência id=15 validada | API nutrition/diary |
| 33 | Metas / split nutricional | OK | OK | NT | — | `/nutrition/goal` |
| 34 | Templates de refeição | OK | OK | NT | — | `/nutrition/meal-templates` |
| 35 | Open Food Facts (busca) | OK | OK | OK | Integrado Android 2026-10-01 | `/api/v1/food/search` |
| 36 | Open Food Facts (detalhe produto) | OK | OK | OK | Valores por 100 g | `/api/v1/food/product/{code}` |
| 37 | Registro por texto (IA) | RESS | RESS | NT | 1 crédito + OpenAI + consentimento | — |
| 38 | Análise foto refeição (IA) | RESS | RESS | NT | 1 crédito + OpenAI | — |
| 39 | Sugestão de refeição (IA) | RESS | RESS | NT | ~20 créditos | — |
| 40 | Auditoria semanal (IA) | RESS | RESS | NT | ~40 créditos | — |
| 41 | Smart Stacks / suplementos | OK | OK | NT | `SupplementsScreen.kt` + log tomada | API `/student/supplements` |
| **Hidratação** |
| 42 | Status / meta / percentual | OK | OK | OK | — | Hydration API validada |
| 43 | Registrar / remover água | OK | OK | OK | +250 ml persistido | POST/DELETE entries |
| 44 | Configurações / relatórios hidratação | OK | OK | NT | Meta auto/manual, clima, relatório 7/14/30d | API v1 `/hydration/settings`, `/reports` |
| **Evolução e avaliações** |
| 45 | Avaliações físicas (CRUD) | OK | OK | NT | POST assessment: PHPUnit OK | — |
| 46 | Resumo / gráficos evolução | OK | OK | NT | — | `/assessments/summary` |
| 47 | Fotos de evolução | RESS | RESS | NT | Premium + consentimento IA | PHPUnit evolution |
| 48 | Relatório IA evolução | RESS | RESS | NT | ~80 créditos; job async testado | `EvolutionSessionAnalysisTest` |
| 49 | Body Analysis (bioimpedância foto) | RESS | RESS | NT | Premium Web + 50 créditos | `BodyAnalysisCreditTest` |
| 50 | PDF avaliação | RESS | OK | NT | Download em Exames; Premium Web | `/student/assessments/{id}/pdf` |
| **IA e chat** |
| 51 | NexBot / Chat IA | RESS | RESS | RESS | Consent 409 sem aceite; 10 créditos/msg | `ChatConsentTest` |
| 52 | Quota Free (8 msg/dia) | RESS | RESS | NT | `CHAT_FREE_DAILY_USER_MESSAGES=8` | Código OK; não testado manual |
| 53 | Orquestrador IA (ações automáticas) | RESS | RESS | OK | `AI_STUDENT_MODULE_WRITES=false` por padrão | `AiStudentWriteGuardTest` |
| **Agenda e profissionais** |
| 54 | Listar profissionais vinculados | OK | OK | OK | — | `/student/professionals` |
| 55 | Buscar / solicitar vínculo | OK | OK | NT | — | API presente |
| 56 | Agendamentos / slots / waitlist | OK | OK | NT | Lista vazia em QA | `/student/appointments` |
| 57 | Calendário visual | OK | PAR | PAR | Web `/calendar`; Android tab Agenda | — |
| **Clínico / paciente híbrido** |
| 58 | Documentos médicos (laudos, receitas) | OK | OK | NT | Download PDF | `/student/medical-documents` |
| 59 | Portal paciente (read-only) | OK | OK | NT | Agenda + documentos wired; contexto via `X-Active-Context-ID` | `PacienteShell.kt` |
| 60 | Mensagens paciente (contexto clínico) | OK | OK | NT | Header contexto obrigatório | `/patient/messages` |
| **Engajamento** |
| 61 | Comunidade (posts/comentários) | OK | OK | NT | — | API community |
| 62 | Reações na comunidade | OK | OK | NT | Chips emoji na `CommunityScreen` | `POST /community/react/{type}/{id}` |
| 63 | Gamificação / Arena / troféus | RESS | RESS | NT | Premium em parte do conteúdo | `/student/gamification` |
| 64 | Descanso ativo | RESS | RESS | OK | Bug 500 corrigido (ActiveRestFavorite.user) | GET active-rest 200 |
| 65 | Grupos de comunicação | OK | OK | NT | `CommunicationGroupsScreen.kt` | `/student/communication-groups` |
| **Outros** |
| 66 | Mensagens com profissional | RESS | RESS | NT | Web middleware premium parcial | `/messages/conversations` |
| 67 | Notificações (contadores) | OK | OK | NT | Push FCM Android | `/notifications/unread-counts` |
| 68 | Health metrics / wearables | RESS | NAO | PAR | Web Premium `/health-metrics/*` | Sem Android |
| 69 | Base de conhecimento (KB) | OK | NAO | PAR | Web `/kb/*` | — |
| 70 | Busca global | OK | NAO | PAR | Web `/global-search` | — |
| 71 | Exportação / relatórios CSV | OK | NAO | PAR | Web `/export`, `/report` | — |
| 72 | LGPD download dados | OK | NAO | PAR | Web `/legal/download-data` | — |
| 73 | Shopping / e-commerce | NAO | NAO | NAO | Android stub explícito | `FitnessStoreScreen.kt` |
| 74 | App lock PIN / biometria | NAO | OK | NT | Android-only | `AppLockScreen.kt` |
| 75 | OmniChat (legado) | NAO | NAO | NAO | Documentado inativo | `funcionalidade_Aluno.md` |
| 76 | Presença | PAR | NAO | NAO | Web inativo/parcial | Seeder menu |
| **Segurança** |
| 77 | IDOR (treinos de outro aluno) | OK | OK | OK | 404/403 | `StudentApiAccessTest` |
| 78 | Aluno → rotas profissionais | OK | OK | OK | 403 | PHPUnit |
| 79 | Isolamento créditos IA (idempotência) | OK | OK | OK | — | `AiCreditSecurityTest` |
| 80 | Cadastro duplicado (e-mail/CPF) | OK | OK | OK | Corrigido 2026-10-01 | 422 API mobile |

---

## Planos Free vs Premium (fonte: código)

| Atributo | Free | Premium |
|----------|------|---------|
| Preço | R$ 0,00 | R$ 29,90/mês |
| Créditos IA/mês | 10 | 1.000 |
| max_workouts | 3 | 20 |
| max_diets | 1 | 10 |
| max_assessments | 1 | 50 |
| trial_days | 0 | 7 |
| Criar ficha própria | Sim (`create_workout`) | Sim |
| Chat Free | 8 msg/dia | Ilimitado (por contador) |

**Pacotes créditos IA (compra avulsa):** 5k/R$49,90 · 10k/R$89,90 · 20k/R$159,90

---

## Correções aplicadas em 2026-10-01

| ID | Descrição | Arquivo(s) |
|----|-----------|------------|
| FIX-01 | Removido bypass Premium para role `paciente` | `CheckPremiumAccess.php` |
| FIX-02 | Relação `user()` em ActiveRestFavorite (HTTP 500) | `ActiveRestFavorite.php` |
| FIX-03 | Cadastro web: unique e-mail/CPF, sem reutilizar conta | `RegisterController.php` |
| FIX-04 | Cadastro mobile paridade (CPF, termos, plano, perfil) | `MobileAuthController.php` |
| FIX-05 | Checkout Free → `activated`; Premium → `pending_payment` | `SubscriptionController.php` |
| FIX-06 | API v1 food search + product | `routes/api.php`, `FoodLookupController` |
| FIX-07 | API v1 créditos IA packages + checkout | `AiCreditController.php` |
| FIX-08 | Feature `create_workout` no plano Free | `PlanSeeder.php`, migration |
| FIX-09 | Limite max_workouts na criação API | `TrainingPlanController.php` |
| FIX-10 | Open Food Facts na Nutrição Android | `NutritionScreen.kt`, `ApiModels.kt` |
| FIX-11 | UI compra créditos IA no Perfil Android | `AiCreditsSection.kt`, `ProfileScreen.kt` |
| FIX-12 | Portal paciente: agenda + documentos | `PacienteShell.kt` |
| FIX-13 | Tela Suplementos + log tomada | `SupplementsScreen.kt` |
| FIX-14 | Tela Grupos de comunicação | `CommunicationGroupsScreen.kt` |
| FIX-15 | Reações comunidade Android | `CommunityScreen.kt`, API react |
| FIX-16 | Download PDF avaliação Android | `ExamsMeasuresScreen.kt` |
| FIX-17 | Hidratação settings + relatórios (API v1 + Android) | `HydrationController.php`, `HydrationScreen.kt` |
| FIX-18 | Reset senha in-app (deep link) | `ResetPasswordDeepLink.kt`, `LoginScreen.kt` |

---

## Itens não testados (homologação)

| Item | Motivo | Risco | Para concluir |
|------|--------|-------|---------------|
| Mercado Pago sandbox E2E | **Fase 0 postergada** — sem `MP_ACCESS_TOKEN` | **Alto** (go-live comercial) | Fase 0: credenciais TEST + ngrok |
| Google OAuth | **Fase 0 postergada** | Médio | Fase 0: credenciais Google |
| E-mail verificação / SMTP | **Fase 0 postergada** | Médio | Fase 0: Mailpit/Mailtrap ou SMTP prod |
| Importação treino por foto | OpenAI (Fase 0) + imagens QA | Alto | Fase 0 + fotos QA |
| Chat IA resposta completa | OpenAI (Fase 0) | Médio | Fase 0 + consent |
| Sessão timeout 60 min | Teste temporal | Baixo | Espera ou mock |
| Android E2E Persona A + Fase 1 | Device/emulador | Alto | `MANUAL_TEST_PLAN.md` § A7 |
| Fase 1 Android (8 itens) | Implementado; falta QA manual | Médio | Checklist § A7 |
| Shopping | Stub | Baixo (se não prometer) | Fase 2: remover menu ou implementar |

---

## Checklist go-live (Aluno)

| # | Critério | Status | Responsável |
|---|----------|--------|-------------|
| 1 | Migration `2026_10_02_010000_*` aplicada em prod | Pendente | DevOps |
| 2 | `php artisan cache:clear` após deploy planos | Pendente | DevOps |
| **Fase 0 (postergada — antes go-live comercial)** |
| 3 | `MP_ACCESS_TOKEN` + webhook homologado | **Postergado** | Financeiro + Backend |
| 4 | `OPENAI_API_KEY` em produção | **Postergado** | DevOps |
| 5 | `GOOGLE_*` OAuth configurado | **Postergado** | DevOps |
| 6 | SMTP para verificação e-mail | **Postergado** | DevOps |
| **Homologação imediata (sem Fase 0)** |
| 7 | Persona A `MANUAL_TEST_PLAN.md` — fluxos críticos | Pendente | QA Mobile |
| 8 | Persona A § A7 — Fase 1 Android (8 itens) | Pendente | QA Mobile |
| 9 | Remover ou ocultar Shopping até launch | Recomendado | Product |
| 10 | 17+ PHPUnit aluno verdes em CI | OK | CI |
| 11 | Fase 1 código entregue (créditos, suplementos, etc.) | **OK** | Mobile |

---

## Referências

- Homologação completa: conversa de homologação 2026-10-01 (relatório na sessão)
- Checklist executável: `docs/TESTE_ALUNO_CHECKLIST.md`
- Plano manual Android: `android/MANUAL_TEST_PLAN.md`
- Inventário funcional: `docs/funcionalidade_Aluno.md`
- Contas QA: `StudentProfileTestSeeder.php` — senha `Teste@123`
- Setup QA: `scripts/qa-aluno-setup.ps1`

---

## Critério para nova validação “APTO”

Considerar **APTO para produção comercial (Aluno)** quando:

1. **Fase 0 concluída:** MP sandbox E2E, OpenAI, OAuth Google, SMTP
2. Fluxos IA críticos testados com OpenAI real (chat, import foto, 1 fluxo nutrição)
3. Persona A + § A7 do `MANUAL_TEST_PLAN.md` aprovadas em device Android
4. Nenhum bloqueador **NAO** de risco Alto permanecer aberto
5. Shopping removido do menu ou implementado de fato

**Homologação interna (sem Fase 0):** pode avançar com fluxos listados em “Homologável agora” acima; itens **RESS** por config externa não são bloqueadores de QA funcional.

**Veredito atual (2026-10-02): APTO COM RESSALVAS** — Fase 1 entregue; Fase 0 postergada; go-live comercial aguarda Fase 0 + QA manual.
