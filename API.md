# API — winbit-rails

Documentación de los endpoints del backend. Base URL: `http://localhost:3000` (local) o la URL de producción.

> **Referencia:** Rutas en `config/routes.rb`. Mantener este archivo actualizado cuando cambien endpoints.

---

## Autenticación

La **API pública** identifica al inversor por su **llave de sesión**: `Authorization: Bearer <token>`. La llave se obtiene con `POST /auth/login` (mail y clave) o `POST /auth/google` (constancia firmada de Firebase) y dura 30 días desde el último uso. El servidor guarda solo su SHA-256 en `investor_sessions`, una fila por dispositivo, así se puede cerrar la sesión de un celular desde el admin. Al cambiar la clave (desde la app, con "Olvidé mi contraseña" o desde el admin) se cierran las sesiones.

- **Con llave:** el inversor sale de la llave. Si el pedido trae además un email (en la URL o en el cuerpo) tiene que ser el de la llave; si no, **403** `No tenés acceso a los datos de otra cuenta`. Una llave vencida, cerrada o desconocida da **401** con `code: "session_required"` (la app manda a iniciar sesión). Una llave de un inversor desactivado da 403.
- **Sin llave (modo convivencia):** mientras `PUBLIC_API_REQUIRE_TOKEN` no sea `true`, el pedido viejo por email sigue andando como antes, pero queda contado en `legacy_public_api_calls` (por día, acción y email). El admin lo ve en Configuración → "Seguridad de la app del inversor".
- **Con `PUBLIC_API_REQUIRE_TOKEN=true`:** todo pedido sin llave da 401 `session_required`, salvo `auth/login`, `auth/google`, `auth/password_reset`, `auth/password_reset/confirm` y `push/config`.

Las rutas `investor/me`, `investor/me/history`, `investor/me/withdrawal_fee_preview` e `investor/me/monthly_report` son iguales a las de `investor/:email`, pero sin email: requieren llave.

Los endpoints de ingreso y de clave tienen límite de intentos y anotan cada intento en `investor_login_events` (ver abajo).

La **API admin** requiere sesión de admin (Google OAuth). Los endpoints admin devuelven 401 si no hay sesión válida.

---

## API Pública (`/api/public/v1`)

Usada por **winbit-app** (portal de inversores).

**Publicación a las 19:00 (Argentina):** lo que ve el inversor se actualiza una vez por día, a las 19:00, con todo junto: operativa, ingresos, retiros y comisiones (`InvestorPublication`). Antes de esa hora, `investor/:email` devuelve capital y rendimientos tal como estaban ayer a las 19:00 (`publishedAt`, `nextUpdateAt`); `investor/:email/history` no lista los movimientos posteriores y muestra las solicitudes ya aprobadas con `status: "APPROVED"` y `reflectsAt` (cuándo impactan en el capital); `strategy_operations` no trae la operación de hoy. El estado de la solicitud y el aviso push llegan en el momento. El admin ve todo apenas se carga.

**Capital disponible para retirar** (`portfolio.availableToWithdrawUSD`; la misma regla valida `POST requests` y `withdrawal_fee_preview`): el menor entre el capital publicado (menos retiros y comisiones aprobados que todavía no se reflejan) y el capital real, menos los retiros pendientes. `withdrawal_fee_preview` acepta `replacesRequestId` al corregir una solicitud pendiente.

### GET /api/public/v1/investor/:email

Obtiene datos del inversor y su portfolio.

**Parámetros:** `email` en la URL (URL-encoded).

**Respuesta 200:**
```json
{
  "data": {
    "investor": {
      "email": "user@example.com",
      "name": "Juan Pérez"
    },
    "portfolio": {
      "currentBalance": 10000.0,
      "totalInvested": 8000.0,
      "accumulatedReturnUSD": 2000.0,
      "accumulatedReturnPercent": 25.0,
      "annualReturnUSD": 1500.0,
      "annualReturnPercent": 18.75,
      "strategyReturnYtdUSD": 500.0,
      "strategyReturnYtdPercent": 6.25,
      "strategyReturnYtdFrom": "2024-01-01",
      "strategyReturnAllUSD": 2000.0,
      "strategyReturnAllPercent": 25.0,
      "strategyReturnAllFrom": "2023-06-01",
      "updatedAt": "2024-01-15T12:00:00.000Z"
    }
  }
}
```

**Errores:** 404 (inversor no existe), 403 (cuenta inactiva).

---

### GET /api/public/v1/investor/:email/history

Obtiene el historial de movimientos del inversor.

**Respuesta 200:**
```json
{
  "data": [
    {
      "id": 123,
      "investorId": 1,
      "date": "2024-01-15T19:00:00.000Z",
      "event": "DEPOSIT",
      "amount": 1000.0,
      "previousBalance": 9000.0,
      "newBalance": 10000.0,
      "status": "COMPLETED",
      "method": "USDT",
      "tradingFeePeriodLabel": null,
      "tradingFeePercentage": null,
      "tradingFeeSource": null,
      "tradingFeeWithdrawalAmount": null
    }
  ]
}
```

**Eventos:** `DEPOSIT`, `WITHDRAWAL`, `WITHDRAWAL_REVERSAL`, `OPERATING_RESULT`, `TRADING_FEE`, `TRADING_FEE_ADJUSTMENT`, `REFERRAL_COMMISSION`, `DEPOSIT_REVERSAL`.

---

### GET /api/public/v1/investor/:email/withdrawal_fee_preview?amount=X

Preview de la comisión CST para un retiro. **Query param `amount` requerido.**

**Respuesta 200:**
```json
{
  "data": {
    "withdrawalAmount": 1000.0,
    "feeAmount": 60.0,
    "feePercentage": 30.0,
    "realizedProfit": 200.0,
    "pendingProfit": 200.0,
    "hasFee": true
  }
}
```

**Errores:** 400/422 si monto inválido o supera el saldo.

---

### GET /api/public/v1/investor/:email/monthly_report

Descarga el PDF de reporte mensual del inversor. El PDF se sirve como `application/pdf` (stream, no URL pública permanente).

**Parámetros:**
- `email` en la URL (URL-encoded). Debe corresponder a un inversor `ACTIVE`.
- `month` (query, opcional) formato `YYYY-MM`. Si se omite, usa el último mes cerrado (mes calendario anterior).

**Respuesta 200:** binario PDF (`Content-Disposition: attachment`).

**Errores:** 404 (inversor inexistente o no hay PDF para ese mes), 403 (cuenta inactiva), 422 (mes inválido).

Nunca devuelve el PDF de otro inversor: el lookup es por el email de la URL.

---

### GET /api/public/v1/wallets

Lista de wallets habilitadas para depósitos.

**Respuesta 200:**
```json
{
  "data": [
    {
      "network": "USDT-TRC20",
      "address": "TXYZ...",
      "icon": "₮"
    }
  ]
}
```

---

### GET /api/public/v1/deposit_options

Opciones de depósito activas (CBU, Lemon, crypto, etc.).

**Respuesta 200:**
```json
{
  "data": [
    {
      "id": 1,
      "category": "CRYPTO",
      "label": "USDT TRC20",
      "currency": "USDT",
      "details": { "address": "...", "network": "TRC20" }
    }
  ]
}
```

---

### POST /api/public/v1/auth/login

Login con email y contraseña (inversores con password).

**Body:**
```json
{
  "email": "user@example.com",
  "password": "secret"
}
```

**Respuesta 200:**
```json
{
  "investor": {
    "email": "user@example.com",
    "name": "Juan"
  },
  "token": "<llave de sesión>",
  "expiresAt": "2027-01-25T15:00:00Z"
}
```

`token` es la llave de sesión de este dispositivo: se manda en `Authorization: Bearer <token>` en los pedidos siguientes. Se ve solo en esta respuesta.

**Errores:**
- 400: falta el email o la clave.
- 401 `Credenciales inválidas`: misma respuesta si la cuenta no existe, si la clave es incorrecta o si es una cuenta Gmail sin clave propia. Para mails `@gmail.com` / `@googlemail.com` se agrega "Si tu cuenta es de Gmail, ingresá con Google.", exista o no la cuenta.
- 403 `Tu cuenta está desactivada`: solo si la clave es correcta.
- 429 `Demasiados intentos. Probá de nuevo en unos minutos.` (con `Retry-After`): más de 5 intentos por minuto desde la misma IP, o 10 intentos fallidos en la última hora para ese email (sumando login y cambio de clave).

Vale la clave propia del inversor o la clave compartida (`INVESTOR_SHARED_LOGIN_PASSWORD`; no vale para cuentas Gmail sin clave propia). Cada intento queda en la tabla `investor_login_events` con `auth_method` (`own_password` / `shared_password` / `google`), `success`, `failure_reason`, IP y navegador; nunca la clave.

---

### POST /api/public/v1/auth/google

Ingreso con Google. La app manda la constancia firmada que entrega Firebase (`currentUser.getIdToken()`).

**Body:** `{ "idToken": "<Firebase ID token>" }`

**Respuesta 200:** igual que `auth/login` (`investor`, `token`, `expiresAt`).

El servidor verifica la firma con las claves públicas de Google (`securetoken@system.gserviceaccount.com`, cacheadas según `Cache-Control`), `alg = RS256`, `aud = FIREBASE_PROJECT_ID`, `iss = https://securetoken.google.com/<FIREBASE_PROJECT_ID>`, vencimiento, `iat`/`auth_time`, `sub` no vacío, `email_verified = true` y `firebase.sign_in_provider = google.com` (rechaza sesiones anónimas).

**Errores:**
- 401 `code: "invalid_google_token"`: la constancia no es válida.
- 403 `code: "not_registered"` (`Investor not found in database`) o `code: "inactive"` (`Investor account is not active`).
- 503 `code: "google_unavailable"`: falta `FIREBASE_PROJECT_ID` en el servidor. La app sigue sin llave (modo convivencia).
- 429: mismo límite por IP que el login.

---

### POST /api/public/v1/auth/logout

Cierra la sesión de este dispositivo (la de la llave del pedido). **204** siempre.

---

### POST /api/public/v1/auth/password_reset

"Olvidé mi contraseña". **Body:** `{ "email": "user@example.com" }`.

**Respuesta 200** siempre igual, exista o no la cuenta: `{ "message": "Si el email corresponde a una cuenta de Winbit, te enviamos un enlace..." }`. Si es de un inversor activo, le llega un mail (sale siempre, no pasa por NotificationGate) con un enlace a `FRONTEND_URL/reset-password?token=...` que **vence en 1 hora y sirve una sola vez** (`generates_token_for :password_reset`, atado a `password_digest`: deja de valer apenas cambia la clave). Hasta 3 mails por hora por email; 5 pedidos por minuto por IP. 400 si falta el email.

---

### POST /api/public/v1/auth/password_reset/confirm

**Body:** `{ "token": "<del enlace>", "new_password": "nueva123" }`

**Respuesta 200:** `{ "message": "Listo, ya podés ingresar con tu nueva contraseña." }`. Cierra todas las sesiones del inversor. No inicia sesión: el inversor entra con la clave nueva.

**Errores:** 400 (faltan datos), 422 `code: "invalid_reset_token"` (enlace vencido, ya usado o de un inversor inactivo), 422 (clave < 6 caracteres), 429.

---

### POST /api/public/v1/auth/change_password

Cambiar contraseña del inversor.

**Body:**
```json
{
  "email": "user@example.com",
  "current_password": "old",
  "new_password": "new123"
}
```

**Respuesta 200:** `{ "message": "Contraseña actualizada correctamente" }`

**Errores:** 400 (faltan campos), 401 `Contraseña actual incorrecta` (también si la cuenta no existe o es Gmail sin clave propia), 422 (nueva contraseña < 6 caracteres), 429 (mismo límite que el login).

Como contraseña actual vale **solo la clave propia** del inversor: la clave compartida no sirve para cambiar la clave.

Con llave, el `email` es opcional (si viene tiene que ser el de la llave; si no, 403) y se cierran las sesiones de los **otros** dispositivos; la de este sigue abierta. Sin llave se cierran todas.

---

### POST /api/public/v1/requests

Crear solicitud de depósito o retiro.

**Body (flat o bajo `request`):**
```json
{
  "email": "user@example.com",
  "type": "DEPOSIT",
  "amount": 1000,
  "method": "USDT",
  "network": "TRC20",
  "transactionHash": "0x...",
  "attachmentUrl": "https://...",
  "lemontag": "@user"
}
```

**Campos:**
- `email` (requerido)
- `type`: `DEPOSIT` | `WITHDRAWAL`
- `amount` (requerido, > 0)
- `method`: `CASH_ARS`, `CASH_USD`, `USDT`, `USDC`, `LEMON_CASH`, `SWIFT`, `CRYPTO`, etc.
- `network`: `TRC20`, `BEP20`, `ERC20`, `POLYGON` (para crypto)
- `transactionHash`, `attachmentUrl`, `lemontag` (opcionales; para depósitos no cash se requiere `attachmentUrl`)
- `replacesRequestId` (opcional): id de una solicitud `PENDING` del mismo inversor que esta corrige. En la misma transacción se crea la nueva y la anterior pasa a `CANCELLED`. El aviso al admin menciona la solicitud corregida; no se manda el aviso de cancelación.

**Respuesta 201:**
```json
{
  "data": {
    "id": 1,
    "investorId": 1,
    "type": "DEPOSIT",
    "amount": 1000.0,
    "method": "USDT",
    "status": "PENDING",
    "requestedAt": "2024-01-15T12:00:00.000Z"
  }
}
```

**Errores:** 400 (datos inválidos, saldo insuficiente para retiro), 404 (inversor no encontrado, o `replacesRequestId` no existe o no es de ese inversor: `Request not found`), 403 (inversor inactivo), 422 (`replacesRequestId` ya no está pendiente: `La solicitud original ya fue procesada y no se puede corregir`; no se crea nada).

---

### POST /api/public/v1/requests/:id/cancel

El inversor cancela una solicitud propia que sigue pendiente. También en `/api/public/requests/:id/cancel`.

**Body (flat o bajo `request`):** `{ "email": "user@example.com" }`

**Respuesta 200:** `{ "data": { ...solicitud, "status": "CANCELLED", "cancelledAt": "..." } }` (mismo formato que el create). Se avisa a los admins por mail; al inversor no.

**Errores:** 404 `Request not found` (no existe una solicitud con ese id para ese email), 422 `La solicitud ya fue procesada y no se puede cancelar` (no está `PENDING`, incluye ya cancelada).

Las solicitudes canceladas aparecen en `history` con `status: "CANCELLED"` e id `request_<id>`, igual que las pendientes y rechazadas. No afectan saldos ni comisiones, y el admin no puede aprobarlas, rechazarlas ni editarlas.

---

## API Admin (`/api/admin/v1`)

Requiere sesión de admin. Usada por el backoffice.

| Método | Endpoint | Descripción |
|--------|----------|-------------|
| POST | `/auth/login` | Login admin (email + password) |
| GET | `/session` | Sesión actual |
| GET | `/dashboard` | Resumen del dashboard |
| GET | `/investors` | Lista de inversores |
| GET | `/investors/:id` | Detalle de inversor |
| POST | `/investors` | Crear inversor |
| PATCH | `/investors/:id` | Actualizar inversor |
| DELETE | `/investors/:id` | Eliminar inversor |
| POST | `/investors/:id/toggle_status` | Activar/desactivar |
| POST | `/investors/:id/revoke_sessions` | Cierra la sesión del inversor en todos sus dispositivos (`{ data: { revoked: N } }`). Queda en el registro de actividad. El listado `/investors` trae `activeSessionsCount`. |
| POST | `/investors/:id/referral_commissions` | Aplicar comisión por referido |
| GET | `/requests` | Lista de solicitudes |
| POST | `/requests` | Crear solicitud |
| PATCH | `/requests/:id` | Actualizar solicitud |
| DELETE | `/requests/:id` | Eliminar solicitud |
| POST | `/requests/:id/approve` | Aprobar solicitud |
| POST | `/requests/:id/reject` | Rechazar solicitud |
| POST | `/requests/:id/reset_approval_to_pending` | Superadmin: deshace la aprobación (elimina los movimientos de historial generados por esa aprobación, deja la solicitud en `PENDING` y recalcula el portfolio). Solo si no hay `OPERATING_RESULT` posterior para el inversor. |
| (nota) | | `requests` incluye `operationNumber` (A-/I-/R-año-correlativo, asignado al aprobar) y `currency` (USDT, USDC o USD). La API pública acepta `asset` (USDT/USDC/USD) al crear una solicitud. |
| GET | `/requests/:id/receipt` | Descarga el comprobante PDF de una solicitud aprobada (lo genera si no existe). |
| GET | `/outgoing_emails` | Correos pendientes de revisión (`?status=all` para todos) y `pendingCount`. |
| GET | `/outgoing_emails/:id` | Detalle con `bodyHtml` para la vista previa. |
| POST | `/outgoing_emails/:id/send` | Envía el correo revisado (adjunta el comprobante si corresponde). |
| POST | `/outgoing_emails/:id/discard` | Descarta el borrador. |
| POST | `/outgoing_emails/:id/schedule` | Confirma el borrador: queda programado y sale solo a las 18:00 (aprobado antes de las 18:00 y pedido antes de las 16:00) o a las 8:00 del siguiente día hábil. Con `scheduled_for` (ISO 8601, futura) se programa a esa fecha y hora, también si ya estaba programado. |
| POST | `/outgoing_emails/:id/unschedule` | Cancela la programación y vuelve a borrador. |
| POST | `/outgoing_emails/:id/regenerate` | Rearma un correo pendiente de ingreso o retiro aprobado con los textos vigentes y regenera su comprobante. Mantiene estado y hora programada. |
| GET | `/deposit_options` | Opciones de depósito |
| GET | `/daily_operating_results` | Operativa diaria |
| GET | `/daily_operating_results/series` | Serie diaria (params: `months`/`offset` o `from`/`to` YYYY-MM-DD) para gráficos/Excel |
| POST | `/daily_operating_results` | Cargar operativa |
| GET | `/operation_day_captures` | Capturas por día: sin `date` devuelve `{date,count}`; con `date=YYYY-MM-DD` lista capturas del día |
| GET | `/operation_day_captures/:id` | Metadata de una captura |
| GET | `/operation_day_captures/:id/image` | Binario PNG de la captura (sesión admin) |
| POST | `/operation_day_captures` | Superadmin: subir PNG (multipart `file`). Solo si existe `StrategyOperation` ese día. Idempotente por `original_filename` |
| GET | `/trading_fees` | Comisiones |
| POST | `/trading_fees` | Aplicar comisión |
| GET | `/trading_fees/investors_summary` | Resumen comisiones por inversor |
| GET | `/email_campaigns/preview` | Preview de campaña email (params: `month` YYYY-MM, opcional `subject`, `body`, `investor_id`). Lista inversores ACTIVE con `{{nombre}}`, `{{ganancia_usd}}`, `{{ganancia_pct}}`, etc. desde MonthlyReportBuilder. |
| POST | `/email_campaigns/send_one` | Envía email personalizado a un inversor (`month`, `subject`, `body`, `investor_id`, opcional `app_button`; con `test_email` va a esa dirección y no se registra). Multipart opcional: `attachment` (PDF/XLSX ≤10MB). Omite NotificationGate. From: `RESEND_FROM_EMAIL` (prod: `Winbit <noreply@winbit.com.ar>`); Reply-To: `RESEND_REPLY_TO` (default `winbit.cfds@gmail.com`). |
| POST | `/email_campaigns/send_mass` | Envía campaña a todos los ACTIVE con email, o a los elegidos con `audience=selected` e `investor_ids[]` (`month`, `subject`, `body`, `confirm=true`, opcional `app_button`). Multipart opcional: `attachments[investor_id]` = archivo PDF/XLSX ≤10MB por destinatario. Se envía con `deliver_now` y cada envío queda en OutgoingEmail como `CAMPAIGN`. Omite NotificationGate. |
| GET | `/email_campaigns/schedules` | Últimos 20 envíos programados de campañas. |
| POST | `/email_campaigns/schedule` | Programa una campaña (`month`, `subject`, `body`, `scheduled_for`, opcional `audience=selected` + `investor_ids[]`, `app_button`). No admite adjuntos. |
| POST | `/email_campaigns/schedules/:id/cancel` | Cancela un envío programado que todavía no salió. |
| GET | `/monthly_report_pdfs` | Lista PDFs de reporte mensual por mes (`month=YYYY-MM` requerido). Devuelve `present`, `missing` y `counts`. |
| POST | `/monthly_report_pdfs/bulk` | Carga masiva. Multipart: `month` + `files[]` (PDFs o ZIP). Por defecto es preview (`preview=true`): no escribe en DB y devuelve `assignments` (filename, parsedName, status assign/replace/skip, investor o reason). Persiste solo con `preview=false` o `confirm=true`. Asigna por nombre `Reporte julio - NOMBRE APELLIDO.pdf`. Con `investor_id` + un PDF, asigna directo a ese inversor. Máx. 15MB por PDF. |
| POST | `/monthly_report_pdfs/generate` | Con `investor_id`: genera ese PDF (Grover) de forma síncrona, `overwrite=true` regenera aunque ya exista. Sin `investor_id` ("generar todos"): encola `InvestorMonthlyReportPdfs::GenerateAllJob` en segundo plano (devuelve 202 `{enqueued: true}` de inmediato) - generar los ~30 PDFs inline superaba el timeout de 30s de Heroku y la memoria del dyno. Reutiliza MonthlyReportBuilder/DocumentData - misma fuente que el Excel. |
| GET | `/monthly_report_pdfs/preview` | Vista previa sin generar PDF (`month`, `investor_id` requeridos). Devuelve `{html, warnings}`: el HTML tal cual va a salir y los avisos de `InvestorMonthlyReportPdfs::Validate`. No persiste nada. |
| POST | `/monthly_report_pdfs/zip` | Devuelve un ZIP con los PDFs ya generados del mes (`month`), nombrados `Reporte <mes> <año> - NOMBRE.pdf`. No genera los que falten (usar `generate` primero). 422 si no hay ninguno. |
| GET | `/monthly_report_pdfs/:id/file` | Descarga el PDF (sesión admin). |
| DELETE | `/monthly_report_pdfs/:id` | Elimina el PDF cargado. |
| GET | `/monthly_report_emails/preview` | Preview de envío de reporte mensual (params: `month` YYYY-MM, opcional `subject`, `body`, `investor_id`). Lista destinatarios elegibles (ACTIVE, balance > 0, PDF del mes) y omitidos. Interpola las mismas variables que campañas (`{{nombre}}` = nombre completo del inversor). |
| POST | `/monthly_report_emails/send_one` | Envía el email del reporte a un inversor (`month`, `subject`, `body`, `investor_id`) con el PDF ya cargado como adjunto (`Reporte julio 2026 - NOMBRE.pdf`). 422 si no es elegible. Omite NotificationGate (`force: true`). |
| POST | `/monthly_report_emails/send_mass` | Envía el reporte a todos los elegibles del mes (`month`, `subject`, `body`, `confirm=true`). Adjunta el PDF almacenado de cada uno. Omite NotificationGate. |
| GET | `/referral_commissions` | Comisiones por referido |
| GET | `/settings` | Configuración |
| PATCH | `/settings` | Actualizar configuración |
| GET | `/app_security` | Pasaje a sesiones con llave de la app del inversor: `tokenRequired` (`PUBLIC_API_REQUIRE_TOKEN`), `googleLoginConfigured` (`FIREBASE_PROJECT_ID`), `activeSessions`, `investorsWithSession` y `legacyCalls` (pedidos sin llave de los últimos 7 días: `totalCalls`, `emails`, `lastCalledAt`). |
| GET | `/activity_logs` | Log de actividad |

---

## Formato de errores

```json
{
  "error": "Mensaje de error",
  "details": { }
}
```

Status HTTP: 400 (bad request), 401 (unauthorized), 403 (forbidden), 404 (not found), 422 (unprocessable entity), 429 (too many requests), 500 (server error).
