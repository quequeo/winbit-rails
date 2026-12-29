# API — winbit-rails

Documentación de los endpoints del backend. Base URL: `http://localhost:3000` (local) o la URL de producción.

> **Referencia:** Rutas en `config/routes.rb`. Mantener este archivo actualizado cuando cambien endpoints.

---

## Autenticación

La **API pública** no requiere token de admin. Los inversores se identifican por el email que viene en la URL o en el pedido. El servidor **no** valida ese email contra Firebase (no hay ningún código que lo haga): el ingreso con Google ocurre en la app.

Los únicos endpoints públicos que verifican una clave son `POST /auth/login` y `POST /auth/change_password`: tienen límite de intentos y anotan cada intento en `investor_login_events` (ver abajo).

La **API admin** requiere sesión de admin (Google OAuth) y, además, la verificación en dos pasos: el código de 6 números de una app autenticadora (TOTP) o un código de respaldo de un solo uso. Sin sesión devuelven 401. Con sesión pero sin el código devuelven 403 `{ "code": "two_factor_required", "setupRequired": true|false }` (`setupRequired: true` = todavía no la activó). La verificación queda en la cookie de sesión, atada al admin y a su activación, y vence a las 12 horas o al salir. 5 códigos mal seguidos bloquean 15 minutos (429 `two_factor_locked`).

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
  }
}
```

**Errores:**
- 400: falta el email o la clave.
- 401 `Credenciales inválidas`: misma respuesta si la cuenta no existe, si la clave es incorrecta o si es una cuenta Gmail sin clave propia. Para mails `@gmail.com` / `@googlemail.com` se agrega "Si tu cuenta es de Gmail, ingresá con Google.", exista o no la cuenta.
- 403 `Tu cuenta está desactivada`: solo si la clave es correcta.
- 429 `Demasiados intentos. Probá de nuevo en unos minutos.` (con `Retry-After`): más de 5 intentos por minuto desde la misma IP, o 10 intentos fallidos en la última hora para ese email (sumando login y cambio de clave).

Vale la clave propia del inversor o la clave compartida (`INVESTOR_SHARED_LOGIN_PASSWORD`; no vale para cuentas Gmail sin clave propia). Cada intento queda en la tabla `investor_login_events` con `auth_method` (`own_password` / `shared_password`), `success`, `failure_reason`, IP y navegador; nunca la clave. El ingreso con Google no pasa por el servidor y no se registra.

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

**Errores:** 400 (datos inválidos, saldo insuficiente para retiro), 404 (inversor no encontrado, o `replacesRequestId` no existe o no es de ese inversor: `Request not found`), 403 (inversor inactivo), 422 (`replacesRequestId` ya no está pendiente: `La solicitud original ya fue procesada y no se puede corregir`; no se crea nada), 423 con `code: "withdrawals_paused"` (retiro con los retiros pausados; también para una corrección de retiro; `error` trae el mensaje para mostrarle al inversor; los depósitos no se ven afectados).

---

### GET /api/public/v1/withdrawals/status

Si los retiros están pausados por el interruptor de emergencia del admin. La app lo consulta para mostrar el aviso y deshabilitar el botón de retirar antes de que el inversor complete el formulario. No incluye el motivo interno ni quién lo pausó.

**Respuesta 200:** `{ "data": { "paused": true, "message": "Los retiros están pausados momentáneamente por una revisión de seguridad. Tus fondos están a salvo. Te avisamos apenas se reanuden." } }` (con la pausa apagada: `paused: false`, `message: null`).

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
| GET | `/two_factor` | Estado de la verificación en dos pasos (`enabled`, `setupRequired`, `verified`, `locked`, `backupCodesRemaining`). No pide el código. |
| POST | `/two_factor/setup` | Genera el secreto (sin activar) y devuelve `secret`, `otpauthUri` y `qrSvg`. 409 si ya está activada. |
| POST | `/two_factor/enable` | `{ code }`: activa con el primer código de la app y devuelve `backupCodes` (10, se muestran una sola vez). Deja la sesión verificada. |
| POST | `/two_factor/verify` | `{ code }` o `{ backup_code }`: verifica la sesión. Devuelve `usedBackupCode` y `backupCodesRemaining`. 422 si el código no sirve, 429 si está bloqueada. |
| POST | `/two_factor/backup_codes` | `{ code }`: códigos de respaldo nuevos (los anteriores dejan de servir). Pide la sesión ya verificada. |
| GET | `/dashboard` | Resumen del dashboard |
| GET | `/investors` | Lista de inversores |
| GET | `/investors/:id` | Detalle de inversor |
| POST | `/investors` | Crear inversor |
| PATCH | `/investors/:id` | Actualizar inversor |
| DELETE | `/investors/:id` | Eliminar inversor |
| POST | `/investors/:id/toggle_status` | Activar/desactivar |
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
| PATCH | `/settings/withdrawals_pause` | Superadmin: pausa o reanuda los retiros (`paused` true/false, `reason` obligatorio, hasta 500 caracteres). Con la pausa prendida: la app no puede crear retiros y `POST /requests/:id/approve` de un retiro (o `POST /requests` de un retiro con `status: APPROVED`) responde 423 `code: "withdrawals_paused"`; los depósitos siguen igual. Queda en el log (`pause_withdrawals` / `resume_withdrawals`, con el motivo) y avisa por mail a contacto@ y a los Super Admins. 422 si falta el motivo o ya estaba en ese estado. `GET /settings` devuelve `withdrawals_pause: { paused, reason, changed_at, changed_by }`. |
| GET | `/activity_logs` | Log de actividad |
| POST | `/admins/:id/reset_two_factor` | Superadmin: reinicia la verificación en dos pasos de otro admin (perdió el celular); la activa de nuevo al entrar. No sobre la propia. Avisa por mail al admin y queda en el log. |

---

## Formato de errores

```json
{
  "error": "Mensaje de error",
  "details": { }
}
```

Status HTTP: 400 (bad request), 401 (unauthorized), 403 (forbidden), 404 (not found), 422 (unprocessable entity), 423 (retiros pausados, `code: "withdrawals_paused"`), 429 (too many requests), 500 (server error).
