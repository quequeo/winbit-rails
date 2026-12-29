import { useCallback, useEffect, useMemo, useState } from "react";
import { api } from "../lib/api";
import { apiErrorText } from "../lib/apiError";
import { formatCurrencyAR, formatDateAR } from "../lib/formatters";
import { exportRequestsToExcel } from "../lib/exportRequestsToExcel";
import type { ApiInvestor, ApiRequest } from "../types";
import { Button } from "../components/ui/Button";
import { Input } from "../components/ui/Input";
import { DatePicker } from "../components/ui/DatePicker";
const METHOD_LABELS: Record<string, string> = {
  USDT: "USDT",
  USDC: "USDC",
  CASH: "Efectivo",
  CASH_USD: "Efectivo USD",
  LEMON_CASH: "Lemon Cash",
  TRANSFER_USD: "Transferencia USD",
  BANK_USD: "Banco USD",
  SWIFT: "SWIFT",
  CRYPTO: "Cripto",
};

const formatMethod = (method: string) => METHOD_LABELS[method] ?? method;

const STATUS_LABELS: Record<string, string> = {
  PENDING: "Pendiente",
  APPROVED: "Aprobado",
  REJECTED: "Rechazado",
  REVERSED: "Revertido",
  CANCELLED: "Cancelada por el inversor",
};

const STATUS_BADGE_CLASSES: Record<string, string> = {
  PENDING: "bg-warning/15 text-warning",
  APPROVED: "bg-success/15 text-success",
  REJECTED: "bg-error/15 text-error",
  REVERSED: "bg-dark-section text-t-muted",
  CANCELLED: "bg-dark-section text-t-dim",
};

const formatStatus = (status: string) => STATUS_LABELS[status] ?? status;

const statusBadgeClass = (status: string) =>
  STATUS_BADGE_CLASSES[status] ?? STATUS_BADGE_CLASSES.REJECTED;

const looksLikePdf = (url: string) => /\.pdf/i.test(url);

const AttachmentViewer = ({ url }: { url: string }) => {
  const ensureAltMedia = (u: string) => {
    if (
      u.includes("firebasestorage.googleapis.com") &&
      !u.includes("alt=media")
    ) {
      return u + (u.includes("?") ? "&" : "?") + "alt=media";
    }
    return u;
  };

  const safeUrl = ensureAltMedia(url);
  const isPdf = looksLikePdf(safeUrl);
  const isDataUrl = safeUrl.startsWith("data:");

  const handleClick = (e: React.MouseEvent) => {
    e.stopPropagation();
    if (!isDataUrl) return;

    // Browsers block navigation to data: URLs in new tabs for security reasons.
    // Convert the data URL to a Blob URL so it can be opened normally.
    e.preventDefault();
    const [header, base64] = safeUrl.split(",");
    const mimeMatch = header.match(/data:([^;]+)/);
    const mimeType = mimeMatch ? mimeMatch[1] : "application/octet-stream";
    const binary = atob(base64);
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
    const blob = new Blob([bytes], { type: mimeType });
    const blobUrl = URL.createObjectURL(blob);
    window.open(blobUrl, "_blank");
    setTimeout(() => URL.revokeObjectURL(blobUrl), 60_000);
  };

  return (
    <a
      href={isDataUrl ? "#" : safeUrl}
      target="_blank"
      rel="noopener noreferrer"
      title={isPdf ? "Ver PDF" : "Ver comprobante"}
      onClick={handleClick}
      className="inline-flex items-center justify-center rounded-md p-1.5 text-t-dim transition-colors hover:bg-primary-dim hover:text-info"
    >
      {isPdf ? (
        <svg
          xmlns="http://www.w3.org/2000/svg"
          viewBox="0 0 24 24"
          fill="none"
          stroke="currentColor"
          strokeWidth="1.75"
          strokeLinecap="round"
          strokeLinejoin="round"
          className="h-4 w-4"
        >
          <path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z" />
          <polyline points="14 2 14 8 20 8" />
          <line x1="16" y1="13" x2="8" y2="13" />
          <line x1="16" y1="17" x2="8" y2="17" />
          <polyline points="10 9 9 9 8 9" />
        </svg>
      ) : (
        <svg
          xmlns="http://www.w3.org/2000/svg"
          viewBox="0 0 24 24"
          fill="none"
          stroke="currentColor"
          strokeWidth="1.75"
          strokeLinecap="round"
          strokeLinejoin="round"
          className="h-4 w-4"
        >
          <rect x="3" y="3" width="18" height="18" rx="2" ry="2" />
          <circle cx="8.5" cy="8.5" r="1.5" />
          <polyline points="21 15 16 10 5 21" />
        </svg>
      )}
    </a>
  );
};

export const RequestsPage = () => {
  const [status, setStatus] = useState("PENDING");
  const [type, setType] = useState("");
  const [investorId, setInvestorId] = useState("");
  const [data, setData] = useState<{
    data?: { requests?: ApiRequest[]; pendingCount?: number };
  } | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busyId, setBusyId] = useState<string | null>(null);
  const [isSuperadmin, setIsSuperadmin] = useState(false);
  const [withdrawalsPaused, setWithdrawalsPaused] = useState(false);
  const [showForm, setShowForm] = useState(false);
  const [formData, setFormData] = useState({
    investor_id: "",
    request_type: "DEPOSIT",
    method: "USDT",
    amount: "",
    network: "",
    wallet_address: "",
    lemontag: "",
    status: "PENDING",
    processed_at: "", // YYYY-MM-DD (optional, used when status=APPROVED/REJECTED)
  });
  const [submitting, setSubmitting] = useState(false);
  const [investors, setInvestors] = useState<ApiInvestor[]>([]);

  const params = useMemo(
    () => ({
      status: status || undefined,
      type: type || undefined,
      investor_id: investorId || undefined,
    }),
    [status, type, investorId],
  );

  const load = useCallback(() => {
    setError(null);
    api
      .getAdminRequests(params)
      .then((res) =>
        setData(
          res as {
            data?: { requests?: ApiRequest[]; pendingCount?: number };
          } | null,
        ),
      )
      .catch((e: unknown) =>
        setError(e instanceof Error ? e.message : "Error"),
      );
  }, [params]);

  useEffect(() => {
    load();
    api
      .getAdminSession()
      .then((res) => {
        const r = res as { data?: { superadmin?: boolean } };
        setIsSuperadmin(Boolean(r?.data?.superadmin));
      })
      .catch(() => {});
    api
      .getAdminSettings()
      .then((res) => {
        const r = res as { data?: { withdrawals_pause?: { paused?: boolean } } };
        setWithdrawalsPaused(Boolean(r?.data?.withdrawals_pause?.paused));
      })
      .catch(() => {});
    api
      .getAdminInvestors()
      .then((res) =>
        setInvestors((res as { data?: ApiInvestor[] } | null)?.data ?? []),
      )
      .catch(() => {});
  }, [load]);

  const approve = async (id: string) => {
    try {
      setBusyId(id);
      await api.approveRequest(id);
      load();
    } catch (e: unknown) {
      setError(apiErrorText(e));
    } finally {
      setBusyId(null);
    }
  };

  const downloadReceipt = async (id: string) => {
    try {
      setBusyId(id);
      await api.downloadRequestReceipt(id);
    } catch (e: unknown) {
      setError(e instanceof Error ? e.message : "Error");
    } finally {
      setBusyId(null);
    }
  };

  const reject = async (id: string) => {
    try {
      setBusyId(id);
      await api.rejectRequest(id);
      load();
    } catch (e: unknown) {
      setError(e instanceof Error ? e.message : "Error");
    } finally {
      setBusyId(null);
    }
  };

  const resetApprovalToPending = async (id: string) => {
    const ok = window.confirm(
      "¿Deshacer esta aprobación? Se eliminan del historial los movimientos generados por esta aprobación (incluida la comisión de retiro si hubiera) y la solicitud vuelve a pendiente para corregir el monto. Solo usar si no hay operativa diaria posterior para este inversor.",
    );
    if (!ok) return;
    try {
      setBusyId(id);
      await api.resetRequestApprovalToPending(id);
      load();
    } catch (e: unknown) {
      setError(e instanceof Error ? e.message : "Error");
    } finally {
      setBusyId(null);
    }
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setSubmitting(true);
    try {
      const amountNum = Number(formData.amount);
      const payload: Parameters<typeof api.createRequest>[0] = {
        investor_id: formData.investor_id,
        request_type: formData.request_type,
        method: formData.method,
        amount: amountNum,
        status: formData.status,
      };
      if (formData.network) payload.network = formData.network;
      if (formData.wallet_address) payload.wallet_address = formData.wallet_address;
      if (formData.lemontag) payload.lemontag = formData.lemontag;
      if (formData.processed_at) {
        payload.requested_at = formData.processed_at;
        payload.processed_at = formData.processed_at;
      }

      // If admin selects APPROVED/REJECTED, backend will apply it immediately.
      await api.createRequest(payload);

      setFormData({
        investor_id: "",
        request_type: "DEPOSIT",
        method: "USDT",
        amount: "",
        network: "",
        wallet_address: "",
        lemontag: "",
        status: "PENDING",
        processed_at: "",
      });
      setShowForm(false);
      load();
    } catch (err: unknown) {
      alert(apiErrorText(err, "Error al guardar solicitud"));
    } finally {
      setSubmitting(false);
    }
  };

  const cancelForm = () => {
    setShowForm(false);
    setFormData({
      investor_id: "",
      request_type: "DEPOSIT",
      method: "USDT",
      amount: "",
      network: "",
      wallet_address: "",
      lemontag: "",
      status: "PENDING",
      processed_at: "",
    });
  };

  if (error) return <div className="text-error">{error}</div>;
  if (!data) return <div className="text-t-muted">Cargando...</div>;

  const requests = data.data?.requests ?? [];
  const pendingCount = data.data?.pendingCount ?? 0;

  return (
    <div className="space-y-6">
      <div className="flex items-start justify-between gap-2 md:gap-4">
        <div>
          <h1 className="text-3xl font-bold text-t-primary">Solicitudes</h1>
          <p className="mt-1 text-sm text-t-muted">
            {pendingCount} solicitud{pendingCount !== 1 ? "es" : ""} pendiente
            {pendingCount !== 1 ? "s" : ""}
          </p>
        </div>
        <Button
          onClick={() => setShowForm(!showForm)}
          className="shrink-0 text-xs md:text-sm px-2 py-1.5 md:px-4 md:py-2"
        >
          {showForm ? "Cancelar" : "+ Agregar Solicitud"}
        </Button>
      </div>

      {withdrawalsPaused && (
        <div
          role="status"
          className="rounded-lg border border-error/40 bg-error/15 p-4 text-sm text-error"
        >
          <strong>Retiros pausados.</strong> No se pueden aprobar retiros hasta
          que un Super Admin los reanude desde Configuración. Los depósitos
          siguen funcionando.
        </div>
      )}

      {showForm && (
        <div className="admin-card p-6">
          <h2 className="text-lg font-semibold text-t-primary mb-4">
            Nueva Solicitud
          </h2>
          <form onSubmit={handleSubmit} className="space-y-4">
            <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
              <div>
                <label
                  htmlFor="request-investor"
                  className="block text-sm font-medium text-t-muted mb-1"
                >
                  Inversor *
                </label>
                <select
                  id="request-investor"
                  required
                  value={formData.investor_id}
                  onChange={(e) =>
                    setFormData({ ...formData, investor_id: e.target.value })
                  }
                  className="w-full rounded-lg border border-b-default px-3 py-2 focus:border-primary focus:outline-none"
                >
                  <option value="">Seleccionar inversor</option>
                  {investors.map((inv) => (
                    <option key={inv.id} value={inv.id}>
                      {inv.name} ({inv.email})
                    </option>
                  ))}
                </select>
              </div>
              <div>
                <label
                  htmlFor="request-type"
                  className="block text-sm font-medium text-t-muted mb-1"
                >
                  Tipo *
                </label>
                <select
                  id="request-type"
                  required
                  value={formData.request_type}
                  onChange={(e) =>
                    setFormData({ ...formData, request_type: e.target.value })
                  }
                  className="w-full rounded-lg border border-b-default px-3 py-2 focus:border-primary focus:outline-none"
                >
                  <option value="DEPOSIT">Depósito</option>
                  <option value="WITHDRAWAL">Retiro</option>
                </select>
              </div>
              <div>
                <label className="block text-sm font-medium text-t-muted mb-1">
                  Método *
                </label>
                <select
                  required
                  value={formData.method}
                  onChange={(e) =>
                    setFormData({ ...formData, method: e.target.value })
                  }
                  className="w-full rounded-lg border border-b-default px-3 py-2 focus:border-primary focus:outline-none"
                >
                  {formData.request_type === "WITHDRAWAL" ? (
                    <>
                      <option value="CRYPTO">Cripto</option>
                      <option value="LEMON_CASH">Lemon Cash</option>
                      <option value="CASH_USD">Efectivo USD</option>
                      <option value="USDT">USDT</option>
                      <option value="USDC">USDC</option>
                    </>
                  ) : (
                    <>
                      <option value="USDT">USDT</option>
                      <option value="USDC">USDC</option>
                      <option value="LEMON_CASH">Lemon Cash</option>
                      <option value="CASH">Efectivo</option>
                      <option value="SWIFT">SWIFT</option>
                    </>
                  )}
                </select>
              </div>
              <div>
                <label className="block text-sm font-medium text-t-muted mb-1">
                  Monto *
                </label>
                <Input
                  type="number"
                  required
                  min="0"
                  step="0.01"
                  value={formData.amount}
                  onChange={(e) =>
                    setFormData({ ...formData, amount: e.target.value })
                  }
                  placeholder="1000"
                />
              </div>
              <div>
                <label className="block text-sm font-medium text-t-muted mb-1">
                  Red (opcional)
                </label>
                <select
                  value={formData.network}
                  onChange={(e) =>
                    setFormData({ ...formData, network: e.target.value })
                  }
                  className="w-full rounded-lg border border-b-default px-3 py-2 focus:border-primary focus:outline-none"
                >
                  <option value="">Sin red</option>
                  <option value="TRC20">TRC20</option>
                  <option value="BEP20">BEP20</option>
                  <option value="ERC20">ERC20</option>
                  <option value="POLYGON">POLYGON</option>
                </select>
              </div>
              <div>
                <label className="block text-sm font-medium text-t-muted mb-1">
                  Dirección wallet
                  {formData.method === "CRYPTO" ? " *" : " (opcional)"}
                </label>
                <Input
                  value={formData.wallet_address}
                  onChange={(e) =>
                    setFormData({ ...formData, wallet_address: e.target.value })
                  }
                  placeholder="0x... / T..."
                  required={formData.method === "CRYPTO"}
                />
              </div>
              {formData.method === "LEMON_CASH" ? (
                <div>
                  <label className="block text-sm font-medium text-t-muted mb-1">
                    Lemontag *
                  </label>
                  <Input
                    value={formData.lemontag}
                    onChange={(e) =>
                      setFormData({ ...formData, lemontag: e.target.value })
                    }
                    placeholder="Ej: $usuario"
                    required
                  />
                </div>
              ) : null}
              <div>
                <label className="block text-sm font-medium text-t-muted mb-1">
                  Estado *
                </label>
                <select
                  required
                  value={formData.status}
                  onChange={(e) =>
                    setFormData({ ...formData, status: e.target.value })
                  }
                  className="w-full rounded-lg border border-b-default px-3 py-2 focus:border-primary focus:outline-none"
                >
                  <option value="PENDING">Pendiente</option>
                  <option value="APPROVED">Aprobado</option>
                  <option value="REJECTED">Rechazado</option>
                </select>
              </div>
              <div>
                <label className="block text-sm font-medium text-t-muted mb-1">
                  Fecha (opcional)
                </label>
                <DatePicker
                  value={formData.processed_at}
                  onChange={(iso) =>
                    setFormData({ ...formData, processed_at: iso })
                  }
                />
                <p className="mt-1 text-xs text-t-dim">
                  Si elegís estado <b>Aprobado</b> o <b>Rechazado</b>, esta
                  fecha se usa para procesar el movimiento (y recalcular
                  balances).
                </p>
              </div>
            </div>
            <div className="flex gap-3">
              <Button type="submit" disabled={submitting}>
                {submitting ? "Guardando..." : "Crear Solicitud"}
              </Button>
              <Button
                type="button"
                onClick={cancelForm}
                className="bg-dark-section hover:bg-primary-dim"
              >
                Cancelar
              </Button>
            </div>
          </form>
        </div>
      )}

      <div className="admin-card p-6">
        <div className="flex flex-wrap items-end gap-4">
          <div>
            <label
              htmlFor="filter-investor"
              className="mb-2 block text-sm font-medium text-t-muted"
            >
              Buscar por inversor
            </label>
            <select
              id="filter-investor"
              className="rounded-md border border-b-default px-3 py-2 min-w-[200px]"
              value={investorId}
              onChange={(e) => setInvestorId(e.target.value)}
            >
              <option value="">Todos</option>
              {investors.map((inv) => (
                <option key={inv.id} value={inv.id}>
                  {inv.name || inv.email}
                </option>
              ))}
            </select>
          </div>
          <div>
            <label
              htmlFor="filter-type"
              className="mb-2 block text-sm font-medium text-t-muted"
            >
              Tipo
            </label>
            <select
              id="filter-type"
              className="rounded-md border border-b-default px-3 py-2"
              value={type}
              onChange={(e) => setType(e.target.value)}
            >
              <option value="">Todos</option>
              <option value="DEPOSIT">Depósitos</option>
              <option value="WITHDRAWAL">Retiros</option>
            </select>
          </div>
          <div>
            <label
              htmlFor="filter-status"
              className="mb-2 block text-sm font-medium text-t-muted"
            >
              Estado
            </label>
            <select
              id="filter-status"
              className="rounded-md border border-b-default px-3 py-2"
              value={status}
              onChange={(e) => setStatus(e.target.value)}
            >
              <option value="">Todos</option>
              <option value="PENDING">Pendientes</option>
              <option value="APPROVED">Aprobados</option>
              <option value="REJECTED">Rechazados</option>
              <option value="REVERSED">Revertidos</option>
              <option value="CANCELLED">Cancelados por el inversor</option>
            </select>
          </div>
          <div className="ml-auto">
            <Button
              type="button"
              onClick={() => exportRequestsToExcel(requests)}
              disabled={requests.length === 0}
              className="text-xs md:text-sm px-3 py-2"
            >
              Exportar a Excel
            </Button>
          </div>
        </div>
      </div>

      {/* Mobile: cards */}
      <div className="grid gap-3 px-1 md:hidden">
        {requests.map((r) => (
          <div
            key={r.id}
            className="w-full overflow-hidden admin-card p-4"
          >
            <div className="flex items-start justify-between gap-3">
              <div className="min-w-0">
                <p className="truncate text-sm font-semibold text-t-primary">
                  {r.investor.name}
                </p>
                <p className="mt-1 text-xs text-t-dim">
                  {formatDateAR(r.requestedAt)}
                  {r.operationNumber ? ` · ${r.operationNumber}` : ""}
                </p>
              </div>
              <span
                className={`shrink-0 inline-flex rounded-full px-2 py-1 text-xs font-semibold ${statusBadgeClass(r.status)}`}
              >
                {formatStatus(r.status)}
              </span>
            </div>

            <div className="mt-3 flex flex-wrap items-center gap-2">
              <span
                className={`inline-flex rounded-full px-2 py-1 text-xs font-semibold ${
                  r.type === "DEPOSIT"
                    ? "bg-info/15 text-info"
                    : "bg-info/15 text-info"
                }`}
              >
                {r.type === "DEPOSIT" ? "Depósito" : "Retiro"}
              </span>
              <span className="text-xs text-t-muted">
                {formatMethod(r.method)}
              </span>
              {r.network ? (
                <span className="text-xs text-t-dim">Red: {r.network}</span>
              ) : null}
              <span className="ml-auto font-mono text-sm font-semibold text-t-primary">
                {formatCurrencyAR(Number(r.amount))}
              </span>
            </div>
            {r.walletAddress ? (
              <p className="mt-2 break-all text-xs text-t-dim">
                Wallet: {r.walletAddress}
              </p>
            ) : null}
            {r.lemontag ? (
              <p className="mt-2 text-xs text-t-dim">
                Lemontag: <span className="font-medium">{r.lemontag}</span>
              </p>
            ) : null}

            {r.type === "WITHDRAWAL" ? null : r.attachmentUrl ? (
              <div className="mt-3">
                <AttachmentViewer url={r.attachmentUrl} />
              </div>
            ) : null}

            {r.status === "PENDING" && (
              <div className="mt-4 flex gap-2">
                <Button
                  size="sm"
                  onClick={() => approve(r.id)}
                  disabled={
                    busyId === r.id ||
                    (withdrawalsPaused && r.type === "WITHDRAWAL")
                  }
                  title={
                    withdrawalsPaused && r.type === "WITHDRAWAL"
                      ? "Retiros pausados"
                      : undefined
                  }
                  className="flex-1"
                >
                  Aprobar
                </Button>
                <Button
                  size="sm"
                  variant="destructive"
                  onClick={() => reject(r.id)}
                  disabled={busyId === r.id}
                  className="flex-1"
                >
                  Rechazar
                </Button>
              </div>
            )}
            {r.status === "APPROVED" ? (
              <div className="mt-4 flex flex-col gap-2">
                <Button
                  size="sm"
                  onClick={() => downloadReceipt(r.id)}
                  disabled={busyId === r.id}
                  className="w-full"
                >
                  Descargar comprobante
                </Button>
                {isSuperadmin ? (
                <Button
                  size="sm"
                  variant="outline"
                  onClick={() => resetApprovalToPending(r.id)}
                  disabled={busyId === r.id}
                  className="w-full"
                >
                  Deshacer aprobación
                </Button>
                ) : null}
              </div>
            ) : null}
          </div>
        ))}
      </div>

      {/* Desktop/tablet: table */}
      <div className="hidden md:block admin-card p-6">
        <div className="overflow-x-auto">
          <table className="min-w-full">
            <thead>
              <tr className="text-left text-sm text-t-dim">
                <th className="py-2">Fecha</th>
                <th className="py-2">Inversor</th>
                <th className="py-2">Tipo</th>
                <th className="py-2">Método</th>
                <th className="py-2">Destino</th>
                <th className="py-2">Monto</th>
                <th className="py-2">Adjunto</th>
                <th className="py-2">Estado</th>
                <th className="py-2 text-right">Acciones</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-b-default">
              {requests.map((r) => (
                <tr key={r.id} className="text-sm">
                  <td className="py-2">
                    {formatDateAR(r.requestedAt)}
                    {r.operationNumber ? (
                      <div className="text-xs text-t-dim">{r.operationNumber}</div>
                    ) : null}
                  </td>
                  <td className="py-2">
                    <p className="font-medium">{r.investor.name}</p>
                  </td>
                  <td className="py-2">
                    <span
                      className={`inline-flex rounded-full px-2 py-1 text-xs font-semibold ${
                        r.type === "DEPOSIT"
                          ? "bg-info/15 text-info"
                          : "bg-info/15 text-info"
                      }`}
                    >
                      {r.type === "DEPOSIT" ? "Depósito" : "Retiro"}
                    </span>
                  </td>
                  <td className="py-2">{formatMethod(r.method)}</td>
                  <td className="py-2">
                    {r.network || r.walletAddress || r.lemontag ? (
                      <div className="space-y-1">
                        <p className="text-xs text-t-muted">{r.network || "—"}</p>
                        {r.walletAddress ? (
                          <p className="max-w-[260px] break-all text-xs text-t-dim">
                            {r.walletAddress}
                          </p>
                        ) : null}
                        {r.lemontag ? (
                          <p className="text-xs text-t-dim">
                            Lemontag: {r.lemontag}
                          </p>
                        ) : null}
                      </div>
                    ) : (
                      <span className="text-t-dim text-sm">—</span>
                    )}
                  </td>
                  <td className="py-2 font-mono font-semibold">
                    {formatCurrencyAR(Number(r.amount))}
                  </td>
                  <td className="py-2">
                    {r.type === "WITHDRAWAL" ? (
                      <span className="text-t-dim text-sm">N/A</span>
                    ) : r.attachmentUrl ? (
                      <AttachmentViewer url={r.attachmentUrl} />
                    ) : (
                      <span className="text-t-dim text-sm">—</span>
                    )}
                  </td>
                  <td className="py-2">
                    <span
                      className={`inline-flex rounded-full px-2 py-1 text-xs font-semibold ${statusBadgeClass(r.status)}`}
                    >
                      {formatStatus(r.status)}
                    </span>
                  </td>
                  <td className="py-2 text-right">
                    {r.status === "PENDING" && (
                      <div className="flex justify-end gap-2">
                        <Button
                          size="sm"
                          onClick={() => approve(r.id)}
                          disabled={
                            busyId === r.id ||
                            (withdrawalsPaused && r.type === "WITHDRAWAL")
                          }
                          title={
                            withdrawalsPaused && r.type === "WITHDRAWAL"
                              ? "Retiros pausados"
                              : undefined
                          }
                        >
                          Aprobar
                        </Button>
                        <Button
                          size="sm"
                          variant="destructive"
                          onClick={() => reject(r.id)}
                          disabled={busyId === r.id}
                        >
                          Rechazar
                        </Button>
                      </div>
                    )}
                    {r.status === "APPROVED" ? (
                      <div className="flex justify-end gap-2">
                        <Button
                          size="sm"
                          onClick={() => downloadReceipt(r.id)}
                          disabled={busyId === r.id}
                        >
                          Comprobante
                        </Button>
                        {isSuperadmin ? (
                          <Button
                            size="sm"
                            variant="outline"
                            onClick={() => resetApprovalToPending(r.id)}
                            disabled={busyId === r.id}
                          >
                            Deshacer aprobación
                          </Button>
                        ) : null}
                      </div>
                    ) : null}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </div>

    </div>
  );
};
