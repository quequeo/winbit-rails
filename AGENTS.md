# AGENTS.md — winbit-rails (Backoffice)

Guía única de convenciones, criterios de aceptación y reglas operativas para el backoffice de Winbit.

## 0) Regla fundamental

Si algo no está claro o hay más de una opción válida, el agente DEBE preguntar antes de actuar. Nunca asumir. Nunca tomar decisiones ambiguas sin confirmación explícita del usuario.

## 0.1) Archivos raíz del repositorio

- `README.md` — Setup, uso y troubleshooting. NO se edita sin autorización.
- `API.md` — Documentación de endpoints (API pública y admin). Consultar y mantener actualizado cuando cambien rutas.
- `FORMULAS.md` — Documentación de fórmulas financieras (TWR, operativa diaria, balance, total invertido). NO se edita sin autorización.
- `CST_FEE_LOGIC.md` — Lógica de cobro de comisión por retiro (CST, Vpcust, rentabilidad, fee sobre ganancia acumulada). Consultar y mantener actualizado cuando cambie la lógica de fees.
- `NEGOCIO_MOVIMIENTOS.md` — Lógica de negocio de depósitos, retiros, operativa diaria y comisión por referido. Referencias a CST y fórmulas.
- `AGENTS.md` — Este archivo. Convenciones y reglas operativas.

**Workspace raíz** (carpeta padre):
- `../PREGUNTAS_CST.md` — Preguntas y respuestas confirmadas sobre CST con el dueño. Complementa `CST_FEE_LOGIC.md`.

## 1) Stack y versiones

- **Backend:** Rails 8 API + SPA server sobre Ruby 3.3.9.
- **Frontend admin (SPA):** React 19 + Vite 7 + TypeScript + Tailwind CSS 4, servido desde `public/`.
- **Tipografía admin:** IBM Plex Sans (cuerpo) e IBM Plex Sans Condensed (títulos h1-h3 y cifras destacadas, via `font-display`), cargadas localmente desde `ui/src/assets/fonts`.

### Diseño visual del frontend admin (referencia para cambios CSS)

**Tokens de color (definidos en `ui/src/index.css` con `@theme`):**

| Token              | Valor                            | Uso                        |
| ------------------ | -------------------------------- | -------------------------- |
| `primary`          | `#479785`                        | Acento principal, botones  |
| `primary-dim`      | `rgba(71, 151, 133, 0.15)`     | Fondos hover suaves        |
| `primary-glow`     | `rgba(71, 151, 133, 0.3)`      | Glow en hover              |
| `dark-bg`          | `#0D0F0E`                        | Fondo base                 |
| `dark-card`        | `rgba(19, 23, 21, 0.75)`         | Fondo de cards             |
| `dark-section`     | `rgba(19, 23, 21, 0.65)`        | Fondo de secciones         |
| `t-primary`        | `#ECE4D5`                        | Texto principal            |
| `t-muted`          | `#A7AAA2`                        | Texto secundario           |
| `t-dim`            | `#6F736D`                        | Texto terciario            |
| `b-default`        | `#28312D`     | Bordes default             |
| `b-accent`         | `rgba(71, 151, 133, 0.35)`      | Bordes activos             |
| `success`          | `#6FB8A4`                        | Estado completado          |
| `warning`          | `#d4bf82`                        | Estado pendiente           |
| `error`            | `#C96C67`                        | Estado rechazado           |

**Fondo global (body):** Radial gradient sutil con dos elipses verdes sobre `#0D0F0E`. Definido en `ui/src/index.css`. NO usar `bg-dark-bg` en contenedores — el gradiente viene del `body`.

**Clase CSS principal:**

| Clase         | Uso                                              |
| ------------- | ------------------------------------------------ |
| `admin-card`  | Card con glassmorphism, hover con glow y elevación |

**Reglas de diseño:**
- Todas las cards usan hover con `translateY(-2px)` + green glow.
- Bordes de cards: `#28312D` (hover: `rgba(71, 151, 133, 0.45)`).
- Botón default: hover con elevación y glow verde.
- Consistencia visual con winbit-app (misma paleta, mismos tokens de status).
- **Base de datos:** PostgreSQL.
- **Serializacion:** JSON directo en controllers (sin serializer gems).
- **Auth admin:** Google OAuth2 vía Devise + OmniAuth.
- **Auth clientes:** Firebase Auth (validación en API pública).
- **Emails:** Resend (AdminMailer, InvestorMailer).
- **Testing backend:** RSpec + SimpleCov.
- **Testing frontend:** Vitest + React Testing Library.
- **Linting:**
  - Ruby: RuboCop (`rubocop-rails-omakase`).
  - Frontend: ESLint 9 (flat config).
  - Seguridad: Brakeman.
- **Deploy:** Heroku (auto-deploy desde GitHub `main`).

## 2) Estructura del repositorio

```text
winbit-rails/
├── app/
│   ├── controllers/
│   │   └── api/
│   │       ├── admin/         # Endpoints del backoffice (auth requerida)
│   │       └── public/        # Endpoints para winbit-app (sin auth admin)
│   ├── models/                # ActiveRecord models (11)
│   ├── services/              # Service objects (10)
│   ├── mailers/               # AdminMailer, InvestorMailer
│   └── views/                 # Solo templates de email (ERB)
├── config/
│   ├── routes.rb
│   └── environments/
├── db/
│   ├── migrate/
│   └── schema.rb
├── lib/
│   └── middleware/            # Custom middleware (NoCacheHtml)
├── spec/                      # RSpec tests
├── ui/                        # Frontend admin (React + Vite + TS)
│   ├── src/
│   │   ├── components/        # UI components + layout
│   │   ├── pages/             # Page components
│   │   └── lib/               # api.ts, formatters.ts
│   └── package.json
├── .ruby-version              # 3.3.9
├── Gemfile
├── Procfile                   # release: db:migrate, web: puma
└── AGENTS.md
```

## 3) Configuración obligatoria

- `.ruby-version` con `3.3.9`.
- `.env` local, versionar solo `.env.example` si existe.
- Variables mínimas:
  - `POSTGRES_HOST`, `POSTGRES_USER`, `POSTGRES_PASSWORD`
  - `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`
  - `RAILS_MASTER_KEY`
  - `CORS_ORIGINS` (comma-separated, incluye Firebase Hosting y localhost)
- CORS con `rack-cors` (inicializado en `config/initializers/cors.rb`).

## 4) Modelos principales

| Modelo | Tabla | Asociaciones clave |
|--------|-------|--------------------|
| `User` | `users` | Admin/Superadmin. `has_many :applied_trading_fees`. Devise + OmniAuth. Roles: `ADMIN`, `SUPERADMIN`. |
| `Investor` | `investors` | `has_one :portfolio`, `has_many :portfolio_histories`, `has_many :investor_requests`, `has_many :trading_fees`. Status: `ACTIVE`/`INACTIVE`. |
| `Portfolio` | `portfolios` | `belongs_to :investor`. Balance y retornos. |
| `PortfolioHistory` | `portfolio_histories` | `belongs_to :investor`. Eventos: `DEPOSIT`, `WITHDRAWAL`, `OPERATING_RESULT`, `TRADING_FEE`, `TRADING_FEE_ADJUSTMENT`, `REFERRAL_COMMISSION`. |
| `InvestorRequest` | `requests` | `belongs_to :investor`. Tipos: `DEPOSIT`/`WITHDRAWAL`. Status: `PENDING`/`APPROVED`/`REJECTED`. |
| `TradingFee` | `trading_fees` | `belongs_to :investor`, `belongs_to :applied_by` (User). Períodos con `period_start`/`period_end`. |
| `DailyOperatingResult` | `daily_operating_results` | `belongs_to :applied_by` (User). Resultado diario (%). |
| `Wallet` | `wallets` | Assets: `USDT`/`USDC`. Networks: `TRC20`/`BEP20`/`ERC20`/`POLYGON`. |
| `ActivityLog` | `activity_logs` | `belongs_to :user`, `belongs_to :target` (polymorphic). Auditoría de acciones admin. |
| `AppSetting` | `app_settings` | Key-value para configuración global. |
| `InvestorSession` | `investor_sessions` | `belongs_to :investor`. Llave de sesión de la app del inversor, una por dispositivo: solo el SHA-256 del token, vence a los 30 días sin uso, se revoca (logout, cambio de clave, admin). |
| `LegacyPublicApiCall` | `legacy_public_api_calls` | Pedidos a la API pública sin llave (app vieja), contados por día, acción y email. |

### Reglas de modelos

- Validaciones de presencia/formato/rangos en modelos.
- Constantes para estados (sin magic strings): `User::ROLES`, `Investor::STATUSES`, etc.
- Scopes con nombres claros.
- Foreign keys siempre.
- Evitar N+1 con `includes`/`preload`. Para asociaciones polimórficas usar `preload`.
- Lógica de negocio en modelos y services, no en controllers.

## 5) API y controllers

### Estructura de namespaces

- `Api::Admin::*` — Requiere sesión admin (Devise). Para el backoffice SPA.
- `Api::Public::*` — Sin auth admin. Para winbit-app (portal de clientes).
- `SpaController` — Sirve `public/index.html` para rutas no-API (catch-all).

### Reglas de controllers

- Strong params obligatorios (`params.permit(...)`) en todo create/update.
- Controllers livianos: autentican, validan params, delegan a services, renderizan JSON.
- Autorización por roles con `before_action :require_superadmin!` para acciones destructivas o sensibles.
- Status HTTP coherentes: `200` ok, `201` create, `204` destroy, `404` not found, `422` validación, `403` forbidden.
- **Paginación:** implementación manual con `page`/`per_page` (default 200, max 200). Devolver `pagination` object en respuesta.
- **N+1:** siempre usar `includes` en queries de `index`.

### Acciones que requieren SUPERADMIN

- `AdminsController`: create, update, destroy
- `InvestorsController`: destroy
- `PortfoliosController`: update
- `SettingsController`: update
- `DailyOperatingResultsController`: create

## 6) Services

Services en `app/services/` para casos de uso:

| Service | Responsabilidad |
|---------|----------------|
| `PortfolioRecalculator` | Recalcula balances y retornos desde PortfolioHistory. |
| `TimeWeightedReturnCalculator` | Calcula TWR por sub-períodos. |
| `DailyOperatingResultApplicator` | Aplica resultados operativos diarios a todos los portfolios activos. |
| `TradingFeeCalculator` | Calcula comisiones de trading por período. |
| `TradingFeeApplicator` | Aplica comisiones calculadas. |
| `ReferralCommissionApplicator` | Aplica comisiones por referido a un inversor. |
| `Requests::Approve` | Aprueba solicitudes, actualiza portfolio, envía emails. |
| `Requests::Reject` | Rechaza solicitudes, envía emails. |
| `ActivityLogger` | Registra acciones admin con metadata. |
| `NotificationGate` | Controla si se envían notificaciones por email. |

### Reglas de services

- Un service por caso de uso.
- No rescatar `StandardError` amplio. Rescatar errores específicos.
- Transacciones cuando se modifican múltiples registros.

## 7) Rutas

- `resources ... only:` siempre.
- `member` para acciones sobre recurso singular (`toggle_status`, `approve`, `reject`).
- Rutas anidadas cuando correspondan (`investors/:id/referral_commissions`).
- Catch-all `*path` para SPA (excluye `/api`, `/users`, `/rails`).

## 8) Testing y cobertura

### Backend (RSpec)

- SimpleCov configurado en `rails_helper.rb`.
- Request specs por recurso/endpoint.
- Model specs para TODOS los modelos.
- Service specs para casos de uso críticos.
- Mailer specs.
- Casos válidos e inválidos (incluyendo 404, 422, 403).

### Frontend admin (Vitest)

- Vitest + React Testing Library + jsdom.
- Tests de componentes: loading, error, render de datos.
- Tests de flujos: submit de formularios, interacciones.
- Mock de API/servicios.
- `findByRole` (no `getByRole`) para elementos que aparecen después de fetch async.

### Correr tests

```bash
# Backend
bundle exec rspec

# Frontend admin
cd ui && npm run test:run

# Todo junto (CI)
bundle exec rspec && npm --prefix ui run test:run
```

## 9) Estilo y calidad de código

### Ruby

- RuboCop con `rubocop-rails-omakase`.
- Overrides en `.rubocop.yml`: trailing commas permitidas, string literals flexibles.
- Métodos pequeños y nombres expresivos.
- Callbacks solo si agregan valor claro.
- Evitar comentarios en código salvo que sean estrictamente necesarios para explicar lógica no obvia.

### TypeScript (frontend admin)

- ESLint 9 (flat config).
- Prettier (no configurado explícitamente, usar defaults de ESLint).
- Componentes funcionales con hooks.
- API layer centralizado en `lib/api.ts`.
- Formato argentino para números: `$XX.XXX,XX` (función manual en `formatters.ts`, NO `toLocaleString`).

## 10) Seguridad

- Auth admin: Google OAuth2 vía Devise (sesión basada en cookies).
- Auth inversores (API pública): llave de sesión `Authorization: Bearer` (`InvestorAuthentication` en `Api::Public::BaseController`, `current_investor`). Se obtiene con `auth/login` o `auth/google` (Firebase ID token verificado con `FirebaseIdTokenVerifier`). Con llave, un email de otro inversor da 403. Sin llave, modo convivencia mientras `PUBLIC_API_REQUIRE_TOKEN` no sea `true`. Ver `API.md`.
- Roles: `ADMIN` (lectura + operaciones básicas), `SUPERADMIN` (todo).
- Strong params en todo controller.
- Brakeman sin warnings críticos (excluir `EOLRuby` en CI).
- CORS configurado para orígenes permitidos.
- Middleware `NoCacheHtml`: previene cache del `index.html` del SPA.

## 11) Deploy

### Heroku

- **Auto-deploy desde GitHub:** push a `main` → deploy automático.
- **NO usar:** `git push heroku main`.
- **Procfile:** `release: bundle exec rails db:migrate` + `web: bundle exec puma -C config/puma.rb`.
- Build del frontend admin: debe hacerse antes del deploy (assets en `public/`).

### CI (GitHub Actions)

Jobs:
1. `scan_ruby` — Brakeman (`bin/brakeman --no-pager -x EOLRuby`)
2. `lint` — RuboCop
3. `test` — RSpec con servicio PostgreSQL
4. `ui_test` — Vitest (frontend admin)

## 12) Protocolo Git y PRs

### Flujo directo a main (cambios visuales / CSS)

Para cambios visuales menores (CSS, estilos, tamaños, colores, spacing) en el frontend admin (`ui/`), se permite pushear directo a main **solo si todos los quality gates pasan**.

**Pasos obligatorios antes de pushear:**

```bash
bundle exec rubocop          # RuboCop — debe pasar sin offenses
bundle exec rspec            # RSpec — todos los tests en verde
npm --prefix ui run test:run # Vitest frontend — todos los tests en verde
```

**Si alguno falla:** corregir el error y volver a correr los tres comandos. NUNCA pushear con errores.

**Si todos pasan:**

```bash
git add -A
git commit -m "Descripción breve del cambio"
git push origin main
```

El push a main triggerea deploy automático a Heroku. NO correr `git push heroku main`.

**Reglas:**
- NUNCA pushear si algún quality gate falla.
- NUNCA commitear archivos `.env` ni secretos.
- NUNCA mencionar IA, Cursor, Claude, Copilot ni herramientas similares en commits.
- Si el cambio toca lógica de backend (Ruby, controllers, services, models), usar el flujo de PR en vez de push directo.

### Flujo completo (PR obligatorio para cambios de lógica)

### Reglas de branches

- Un branch por cambio puntual y atómico.
- Nombres de branch: `feature/<descripcion-corta>` o `fix/<descripcion-corta>`.
- Base siempre: `main`.

### Reglas de commits

- Mensaje conciso (1-2 líneas).
- NO usar prefijos tipo `chore`, `fix`, `feat`, `feature`, `docs`, `refactor`, `style`, `test`, `perf`, `ci`, `build` ni variantes similares en el mensaje del commit.
- NUNCA mencionar Cursor, Claude, AI, LLM, copilot ni herramientas de IA.
- PROHIBIDO cualquier trailer `Co-authored-by` que mencione IA.
- Usar `git -c commit.cleanup=verbatim` para evitar trailers automáticos.

### Flujo de trabajo (PR obligatorio)

1. `git checkout main && git pull origin main`
2. `git checkout -b feature/<nombre>`
3. Implementar cambio + tests
4. Verificar: `bundle exec rspec && bundle exec rubocop && npm --prefix ui run test:run`
5. `git add` (solo archivos relevantes, nunca secretos)
6. `git commit` (mensaje conciso)
7. `git push -u origin feature/<nombre>`
8. `gh pr create` (título descriptivo, body con summary y test plan)
9. Esperar que CI pase (Brakeman, RuboCop, RSpec, Vitest)
10. `gh pr merge --squash --delete-branch`
11. Volver a paso 1 para siguiente cambio

### Pre-push

- `bundle exec rspec` (todos en verde)
- `bundle exec rubocop` (sin offenses)
- `npm --prefix ui run test:run` (frontend en verde)
- Si alguno falla, corregir antes de pushear.

### Permisos operativos

El agente tiene autorización para: `git add`, `commit`, `push`, `gh pr create`, `gh pr merge`.

Condiciones:
- Cambios atómicos y trazables.
- Quality gates en verde (local + CI).
- Sin secretos versionados.
- No comandos destructivos salvo solicitud explícita.

## 13) Convenciones de negocio

- **Event names:** Siempre en inglés mayúsculas (`DEPOSIT`, `WITHDRAWAL`, `PROFIT`, `TRADING_FEE`, etc.).
- **Status:** `PENDING`, `COMPLETED`, `REJECTED`, `ACTIVE`, `INACTIVE`, `APPROVED`.
- **Formato numérico:** Argentino `$XX.XXX,XX` (punto miles, coma decimales).
- **Emails de soporte:** contacto@winbit.com.ar
- **Admins autorizados:** jaimegarciamendez@gmail.com, winbit.cfds@gmail.com

## 14) Qué NO hacer

1. NO hacer `git push heroku main` (auto-deploy desde GitHub).
2. NO usar `toLocaleString` para formato argentino.
3. NO usar nombres de eventos en español (siempre inglés).
4. NO commitear sin pasar tests y linters.
5. NO crear archivos .md sin que el usuario lo pida.
6. NO usar `getByRole` para elementos async en tests (usar `findByRole`).
7. NO rescatar `StandardError` amplio en services.
8. NO permitir acciones destructivas sin `require_superadmin!`.
