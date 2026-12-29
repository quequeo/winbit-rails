import { useCallback, useEffect, useState } from "react";
import { api } from "../lib/api";
import { formatCurrencyAR, formatDateAR } from "../lib/formatters";
import { Select } from "../components/ui/Select";

type ActivityLog = {
  id: number;
  action: string;
  action_description: string;
  user: {
    id: string;
    name: string;
    email: string;
  };
  target: {
    type: string;
    id: string;
    display: string;
  };
  metadata: Record<string, unknown>;
  created_at: string;
};

type Pagination = {
  page: number;
  per_page: number;
  total: number;
  total_pages: number;
};

export const ActivityLogsPage = () => {
  const [logs, setLogs] = useState<ActivityLog[]>([]);
  const [pagination, setPagination] = useState<Pagination | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [currentPage, setCurrentPage] = useState(1);
  const [filterAction, setFilterAction] = useState("");

  const fetchLogs = useCallback(
    async (page: number = 1) => {
      try {
        setLoading(true);
        setError(null);

        const params: {
          page: number;
          per_page: number;
          filter_action?: string;
        } = {
          page,
          per_page: 20,
        };
        if (filterAction) params.filter_action = filterAction;

        const res = (await api.getActivityLogs(params)) as {
          data?: { logs?: ActivityLog[]; pagination?: Pagination };
        } | null;
        setLogs(res?.data?.logs ?? []);
        setPagination(res?.data?.pagination ?? null);
        setCurrentPage(page);
      } catch (err: unknown) {
        console.error("❌ Error fetching activity logs:", err);
        setError(
          err instanceof Error ? err.message : "Error al cargar actividad",
        );
      } finally {
        setLoading(false);
      }
    },
    [filterAction],
  );

  useEffect(() => {
    void fetchLogs(1);
  }, [fetchLogs]);

  const formatDate = (dateString: string) => {
    return formatDateAR(dateString);
  };

  const KEY_LABELS: Record<string, string> = {
    nuevo_valor: "Nuevo valor",
    emails: "Emails",
    cantidad: "Cantidad",
    amount: "Monto",
    status: "Estado",
    from: "Desde",
    to: "Hacia",
    reason: "Razón",
    request_type: "Tipo",
    method: "Método",
    network: "Red",
    label: "Etiqueta",
    category: "Categoría",
    active: "Activo",
  };

  const VALUE_LABELS: Record<string, string> = {
    WITHDRAWAL: "Retiro",
    DEPOSIT: "Depósito",
    BANK_USD: "Banco (USD)",
    CASH_USD: "Efectivo (USD)",
    CRYPTO: "Cripto",
    LEMON: "Lemon",
    ACTIVE: "Activo",
    INACTIVE: "Inactivo",
    PENDING: "Pendiente",
    APPROVED: "Aprobado",
    REJECTED: "Rechazado",
    CANCELLED: "Cancelada por el inversor",
  };

  const formatValue = (key: string, value: unknown): string => {
    if (typeof value === "boolean") return value ? "Sí" : "No";
    if (
      typeof value === "number" &&
      (key === "amount" || key === "from" || key === "to")
    ) {
      return formatCurrencyAR(value);
    }
    const str = String(value);
    return VALUE_LABELS[str] ?? str;
  };

  const getActionBadgeColor = (action: string) => {
    if (action.includes("approve") || action.includes("activate"))
      return "bg-success/15 text-success";
    if (
      action.includes("reject") ||
      action.includes("delete") ||
      action.includes("deactivate") ||
      action.includes("void")
    )
      return "bg-error/15 text-error";
    if (action.includes("create") || action.includes("apply"))
      return "bg-info/15 text-info";
    if (action.includes("update") || action.includes("toggle"))
      return "bg-warning/15 text-warning";
    if (action.includes("distribute")) return "bg-info/15 text-info";
    return "bg-dark-section text-t-muted";
  };

  if (loading && logs.length === 0) {
    return (
      <div className="admin-card p-6">
        <div className="text-t-muted">Cargando actividad...</div>
      </div>
    );
  }

  return (
    <div className="admin-card p-6">
      {/* Header */}
      <div className="mb-6 border-b border-b-default pb-4">
        <h2 className="text-2xl font-semibold text-t-primary">
          Registro de Actividad
        </h2>
        <p className="mt-1 text-sm text-t-muted">
          Historial completo de acciones realizadas por los administradores
        </p>
      </div>

      {/* Filters */}
      <div className="mb-6 flex flex-wrap gap-4">
        <div className="flex-1 min-w-[200px]">
          <label
            htmlFor="filterAction"
            className="mb-1 block text-sm font-medium text-t-muted"
          >
            Filtrar por acción
          </label>
          <Select
            id="filterAction"
            value={filterAction}
            onChange={(v) => setFilterAction(v)}
            portal
            options={[
              { value: "", label: "Todas las acciones" },
              { value: "create_request", label: "Solicitud creada" },
              { value: "update_request", label: "Solicitud actualizada" },
              { value: "approve_request", label: "Aprobar solicitud" },
              { value: "reject_request", label: "Rechazar solicitud" },
              { value: "create_investor", label: "Crear inversor" },
              { value: "update_investor", label: "Actualizar inversor" },
              { value: "deactivate_investor", label: "Desactivar inversor" },
              { value: "activate_investor", label: "Activar inversor" },
              { value: "delete_investor", label: "Eliminar inversor" },
              {
                value: "apply_referral_commission",
                label: "Comisión por referido",
              },
              { value: "apply_trading_fee", label: "Trading fee aplicado" },
              { value: "update_trading_fee", label: "Trading fee actualizado" },
              { value: "void_trading_fee", label: "Trading fee anulado" },
              {
                value: "apply_daily_operating_result",
                label: "Operativa diaria aplicada",
              },
              {
                value: "edit_daily_operating_result",
                label: "Operativa diaria editada",
              },
              {
                value: "edit_operation_notes",
                label: "Observaciones editadas",
              },
              {
                value: "create_deposit_option",
                label: "Opción depósito creada",
              },
              {
                value: "update_deposit_option",
                label: "Opción depósito actualizada",
              },
              {
                value: "delete_deposit_option",
                label: "Opción depósito eliminada",
              },
              {
                value: "toggle_deposit_option",
                label: "Opción depósito activada/desactivada",
              },
              { value: "distribute_profit", label: "Ganancias distribuidas" },
              { value: "create_admin", label: "Crear admin" },
              { value: "update_admin", label: "Actualizar admin" },
              { value: "delete_admin", label: "Eliminar admin" },
              {
                value: "enable_admin_two_factor",
                label: "Verificación en dos pasos activada",
              },
              {
                value: "use_admin_backup_code",
                label: "Ingreso con código de respaldo",
              },
              {
                value: "regenerate_admin_backup_codes",
                label: "Códigos de respaldo nuevos",
              },
              {
                value: "reset_admin_two_factor",
                label: "Verificación en dos pasos reiniciada",
              },
              { value: "pause_withdrawals", label: "Retiros pausados" },
              { value: "resume_withdrawals", label: "Retiros reanudados" },
              { value: "update_settings", label: "Actualizar configuración" },
            ]}
          />
        </div>
      </div>

      {error && (
        <div className="mb-4 rounded-lg bg-error/15 p-4 text-sm text-error">
          {error}
        </div>
      )}

      {/* Mobile Cards (visible on small screens) */}
      <div className="md:hidden space-y-4">
        {logs.length === 0 ? (
          <div className="text-center py-8 text-sm text-t-dim">
            No hay actividad registrada
          </div>
        ) : (
          logs.map((log) => (
            <div
              key={log.id}
              className="bg-dark-card border border-b-default rounded-lg p-4"
            >
              {/* Fecha */}
              <div className="text-xs text-t-dim mb-2">
                {formatDate(log.created_at)}
              </div>

              {/* Badge de acción */}
              <div className="mb-3">
                <span
                  className={`inline-flex rounded-full px-3 py-1 text-xs font-semibold ${getActionBadgeColor(log.action)}`}
                >
                  {log.action_description}
                </span>
              </div>

              {/* Admin */}
              <div className="mb-3 pb-3 border-b border-b-default">
                <div className="text-xs font-medium text-t-dim mb-1">
                  Administrador
                </div>
                <div className="font-medium text-sm text-t-primary">
                  {log.user.name}
                </div>
                <div className="text-xs text-t-dim">{log.user.email}</div>
              </div>

              {/* Objetivo */}
              <div className="mb-3">
                <div className="text-xs font-medium text-t-dim mb-1">
                  Objetivo
                </div>
                <div className="text-sm font-medium text-t-primary">
                  {log.target.display}
                </div>
                <div className="text-xs text-t-dim">
                  {log.target.type} #{log.target.id}
                </div>
              </div>

              {/* Detalles */}
              {log.metadata && Object.keys(log.metadata).length > 0 && (
                <div>
                    <div className="text-xs font-medium text-t-dim mb-1">
                    Detalles
                  </div>
                  <div className="space-y-1">
                    {Object.entries(log.metadata).map(([key, value]) => (
                      <div key={key} className="text-xs">
                        <span className="font-medium text-t-muted">
                          {KEY_LABELS[key] ?? key}:
                        </span>{" "}
                        <span className="text-t-muted">
                          {formatValue(key, value)}
                        </span>
                      </div>
                    ))}
                  </div>
                </div>
              )}
            </div>
          ))
        )}
      </div>

      {/* Desktop Table (hidden on small screens) */}
      <div className="hidden md:block overflow-x-auto">
        <table className="min-w-full divide-y divide-b-default">
          <thead className="bg-dark-section">
            <tr>
              <th className="px-4 py-3 text-left text-xs font-medium uppercase tracking-wider text-t-dim">
                Fecha
              </th>
              <th className="px-4 py-3 text-left text-xs font-medium uppercase tracking-wider text-t-dim">
                Admin
              </th>
              <th className="px-4 py-3 text-left text-xs font-medium uppercase tracking-wider text-t-dim">
                Acción
              </th>
              <th className="px-4 py-3 text-left text-xs font-medium uppercase tracking-wider text-t-dim">
                Objetivo
              </th>
              <th className="px-4 py-3 text-left text-xs font-medium uppercase tracking-wider text-t-dim">
                Detalles
              </th>
            </tr>
          </thead>
          <tbody className="divide-y divide-b-default bg-dark-card">
            {logs.length === 0 ? (
              <tr>
                <td
                  colSpan={5}
                  className="px-4 py-8 text-center text-sm text-t-dim"
                >
                  No hay actividad registrada
                </td>
              </tr>
            ) : (
              logs.map((log) => (
                <tr key={log.id} className="hover:bg-primary-dim">
                  <td className="whitespace-nowrap px-4 py-3 text-sm text-t-primary">
                    {formatDate(log.created_at)}
                  </td>
                  <td className="px-4 py-3 text-sm">
                    <div className="font-medium text-t-primary">
                      {log.user.name}
                    </div>
                    <div className="text-t-dim">{log.user.email}</div>
                  </td>
                  <td className="px-4 py-3 text-sm">
                    <span
                      className={`inline-flex rounded-full px-2 py-1 text-xs font-semibold ${getActionBadgeColor(log.action)}`}
                    >
                      {log.action_description}
                    </span>
                  </td>
                  <td className="px-4 py-3 text-sm">
                    <div className="font-medium text-t-primary">
                      {log.target.display}
                    </div>
                    <div className="text-xs text-t-dim">
                      {log.target.type} #{log.target.id}
                    </div>
                  </td>
                  <td className="px-4 py-3 text-sm text-t-dim">
                    {log.metadata && Object.keys(log.metadata).length > 0 ? (
                      <div className="max-w-xs">
                        {Object.entries(log.metadata).map(([key, value]) => (
                          <div key={key} className="text-xs mb-1">
                            <span className="font-medium text-t-muted">
                              {KEY_LABELS[key] ?? key}:
                            </span>{" "}
                            <span className="text-t-muted">
                              {formatValue(key, value)}
                            </span>
                          </div>
                        ))}
                      </div>
                    ) : (
                      <span className="text-t-dim">—</span>
                    )}
                  </td>
                </tr>
              ))
            )}
          </tbody>
        </table>
      </div>

      {/* Pagination */}
      {pagination && pagination.total_pages > 1 && (
        <div className="mt-6 flex items-center justify-between border-t border-b-default pt-4">
          <div className="text-sm text-t-muted">
            Página {pagination.page} de {pagination.total_pages} (
            {pagination.total} registros)
          </div>
          <div className="flex gap-2">
            <button
              onClick={() => fetchLogs(currentPage - 1)}
              disabled={currentPage === 1 || loading}
              className="rounded-lg border border-b-default bg-dark-card px-3 py-2 text-sm font-medium text-t-muted hover:bg-primary-dim disabled:cursor-not-allowed disabled:opacity-50"
            >
              Anterior
            </button>
            <button
              onClick={() => fetchLogs(currentPage + 1)}
              disabled={currentPage === pagination.total_pages || loading}
              className="rounded-lg border border-b-default bg-dark-card px-3 py-2 text-sm font-medium text-t-muted hover:bg-primary-dim disabled:cursor-not-allowed disabled:opacity-50"
            >
              Siguiente
            </button>
          </div>
        </div>
      )}
    </div>
  );
};
