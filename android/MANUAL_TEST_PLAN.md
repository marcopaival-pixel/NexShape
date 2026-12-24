# Plano de testes manual — v1.8.2

Executar num **build release** (AAB/APK release) contra **backend HTTPS** de staging ou produção.

**Testadores:** 1 conta **aluno** + 1 conta **profissional** (ideal: 1 conta com ambos os roles).

Registar: dispositivo, Android version, data, resultado (OK / FALHA + notas).

**Matriz de status:** `docs/STATUS_ALUNO_2026-10-01.md`

---

## Roadmap de homologação (Aluno)

| Fase | Escopo | Status | Bloqueia QA agora? |
|------|--------|--------|-------------------|
| **Fase 0** | Config externa: Mercado Pago, OpenAI, Google OAuth, SMTP | **Postergada** (fazer antes do go-live comercial) | **Não** — só impede testes de pagamento real, IA E2E, login Google e e-mail |
| **Fase 1** | Paridade Android (créditos IA, suplementos, grupos, reações, PDF, hidratação avançada, reset in-app, portal paciente) | **Implementada** — validar § A7 | **Não** — executar QA manual |
| **Fase 2+** | Shopping, gráficos progressão, health metrics, etc. | Pendente | Não |

### Homologável agora (sem Fase 0)

Treino, nutrição manual, Open Food Facts, hidratação (incl. settings/relatórios), suplementos, grupos, comunidade (posts + reações), documentos, PDF avaliação, portal paciente, plano Free, descanso ativo, perfil, reset via deep link `nexshape://reset-password?token=...&email=...`.

### Adiar até Fase 0

- A5.3 checkout Premium pago (Mercado Pago)
- A6.2 chat com resposta IA real (OpenAI)
- Login Google
- E-mail de verificação / reset só por link SMTP (reset in-app § A7.8 cobre API)

---

## Pré-condições

- [ ] Contas criadas e activas no Laravel
- [ ] Profissional com aluno vinculado (`pacientes`)
- [ ] `google-services.json` no build (se testar push)
- [ ] App instalado via internal testing ou APK release

---

## Persona A — Aluno

### A1 — Autenticação

| Passo | Acção | Esperado |
|-------|--------|----------|
| 1 | Abrir app | Splash NexShape |
| 2 | Login e-mail/senha válidos | Entra no modo aluno |
| 3 | Perfil → ver nome e e-mail | Dados correctos |
| 4 | Matar app e reabrir (bloqueio ON) | PIN/biometria ou ecrã bloqueio |
| 5 | Perfil → Sair | Volta ao login; relogin funciona |

### A2 — Treino

| Passo | Acção | Esperado |
|-------|--------|----------|
| 1 | Tab Treino | Lista planos |
| 2 | Abrir plano | Exercícios visíveis |
| 3 | Registar série (se disponível) | Grava local/remoto |
| 4 | Modo avião → registar → rede ON | Sync sem perda (WorkManager) |

### A3 — Evolução

| Passo | Acção | Esperado |
|-------|--------|----------|
| 1 | Tab Evolução → Medidas | Lista avaliações |
| 2 | Adicionar medida | 201 / aparece na lista |
| 3 | Tab Fotos → adicionar da galeria | Upload OK; imagem carrega |

### A4 — Agenda

| Passo | Acção | Esperado |
|-------|--------|----------|
| 1 | Tab Agenda | Profissionais vinculados |
| 2 | Ver slots + agendar | Consulta criada |

### A5 — Assinatura

| Passo | Acção | Esperado |
|-------|--------|----------|
| 1 | Perfil → planos | Lista `/subscriptions/plans` |
| 2 | Plano grátis → Ativar | Mensagem sucesso |
| 3 | Plano pago → Assinar (se gateway activo) | Browser abre; voltar ao app |
| 4 | Deep link ou botão "Já paguei" | Mensagem status; sem crash |

### A6 — Chat / Nutrição (smoke)

| Passo | Acção | Esperado |
|-------|--------|----------|
| 1 | Nutrição → dia actual | Carrega ou vazio |
| 2 | Chat → enviar mensagem | Resposta ou histórico *(resposta IA real: Fase 0)* |

### A7 — Fase 1 Android (paridade 2026-10-02)

Conta sugerida: `aluno.completo@test.nexshape` (senha `Teste@123`). Paciente híbrido: `aluno.paciente@test.nexshape`.

| # | Passo | Acção | Esperado | OK |
|---|-------|--------|----------|-----|
| A7.1 | Créditos IA | Perfil → secção Créditos de IA | Saldo + pacotes listados; Comprar abre browser *(pagamento: Fase 0)* | ☐ |
| A7.2 | Suplementos | Home → Suplementos | Lista protocolos; Tomado atualiza | ☐ |
| A7.3 | Grupos | Home → Grupos de comunicação | Lista grupos aprovados | ☐ |
| A7.4 | Reações | Comunidade → post → emoji | Contador reacções actualiza | ☐ |
| A7.5 | PDF avaliação | Home → Avaliações e Exames → PDF | Ficheiro em Downloads | ☐ |
| A7.6 | Hidratação avançada | Home → Hidratação → Configurações + Relatório | Meta salva; barras 7/14/30d | ☐ |
| A7.7 | Portal paciente | Login `aluno.paciente` → contexto → Agenda / Documentos | `PacienteAgendaScreen` e documentos carregam | ☐ |
| A7.8 | Reset in-app | Deep link `nexshape://reset-password?token=...&email=...` | Dialog nova senha; login com senha nova | ☐ |

---

## Persona B — Profissional

### B1 — Modo Pro

| Passo | Acção | Esperado |
|-------|--------|----------|
| 1 | Perfil → Modo Profissional | Tabs Pro visíveis |
| 2 | Painel | Stats carregam |

### B2 — Alunos

| Passo | Acção | Esperado |
|-------|--------|----------|
| 1 | Tab Alunos | Lista vinculados |
| 2 | Seleccionar aluno | Banner "Aluno activo" |
| 3 | Tab Clínico activa | Acompanhamento disponível |

### B3 — Clínico

| Passo | Acção | Esperado |
|-------|--------|----------|
| 1 | Treinos → listar | Planos do aluno |
| 2 | Prescrever treino rápido | Plano criado |
| 3 | Avaliações → nova | Registo OK |
| 4 | Fotos → FAB upload | Foto na grelha |

### B4 — Agenda e alertas

| Passo | Acção | Esperado |
|-------|--------|----------|
| 1 | Tab Agenda | Consultas do dia |
| 2 | Tab Alertas | Lista alertas |
| 3 | Marcar lido | Estado actualiza |

### B5 — Push (requer FCM)

| Passo | Acção | Esperado |
|-------|--------|----------|
| 1 | Criar `HealthAlert` no backend para aluno vinculado | Push no dispositivo Pro |
| 2 | Toque na notificação | App abre (smoke) |

---

## Persona C — Segurança release

| # | Teste | OK |
|---|--------|-----|
| 1 | Build **release** — login só HTTPS (sem XAMPP HTTP) | ☐ |
| 2 | Bloqueio PIN: activar, background, desbloquear | ☐ |
| 3 | Bloqueio biométrico (se hardware) | ☐ |
| 4 | Logout revoga sessão (login noutro device ou token inválido) | ☐ |

---

## Critério de saída (go / no-go internal testing)

**GO (homologação interna, sem Fase 0)** se:

- A1, A2, A3, A7 passam sem falha crítica
- B1, B2, B3 passam sem falha crítica
- Zero crash em fluxos principais
- Login release HTTPS OK

**GO comercial** adicionalmente exige Fase 0 (MP, OpenAI, OAuth, SMTP) — ver `docs/STATUS_ALUNO_2026-10-01.md`.

**NO-GO** se:

- Crash em cold start ou login release
- Perda de dados de treino após sync
- Push obrigatório para negócio e não funciona (documentar workaround)

---

## Registo de execução

| Data | Testador | Build (versionCode) | Backend URL | Resultado |
|------|----------|---------------------|-------------|-----------|
| | | 4 / 1.8.1 | | |

Notas:
