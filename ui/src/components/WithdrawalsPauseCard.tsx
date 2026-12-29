import { useEffect, useState } from "react";
import { api } from "../lib/api";
import { apiErrorText } from "../lib/apiError";
import { formatDateAR } from "../lib/formatters";

export type WithdrawalsPauseState = {
  paused: boolean;
  reason: string | null;
  changed_at: string | null;
  changed_by: string | null;
};

const EMPTY_STATE: WithdrawalsPauseState = {
  paused: false,
  reason: null,
  changed_at: null,
  changed_by: null,
};

const REASON_MAX_LENGTH = 500;

// Interruptor de emergencia: con la pausa prendida los inversores no pueden
// pedir retiros y el panel no deja aprobar los pendientes. Solo un Super Admin
// lo cambia, siempre con un motivo que queda en el registro de actividad.
export const WithdrawalsPauseCard = () => {
  const [loading, setLoading] = useState(true);
  const [state, setState] = useState<WithdrawalsPauseState>(EMPTY_STATE);
  const [isSuperadmin, setIsSuperadmin] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [dialogOpen, setDialogOpen] = useState(false);
  const [reason, setReason] = useState("");
  const [saving, setSaving] = useState(false);
  const [dialogError, setDialogError] = useState<string | null>(null);

  useEffect(() => {
    let isMounted = true;
    Promise.all([
      api.getAdminSettings(),
      api.getAdminSession().catch(() => null),
    ])
      .then(([settings, session]) => {
        if (!isMounted) return;
        const s = settings as {
          data?: { withdrawals_pause?: WithdrawalsPauseState };
        } | null;
        setState(s?.data?.withdrawals_pause ?? EMPTY_STATE);
        const sess = session as { data?: { superadmin?: boolean } } | null;
        setIsSuperadmin(Boolean(sess?.data?.superadmin));
      })
      .catch((e: unknown) => {
        if (isMounted) setError(apiErrorText(e, "Error al cargar el estado"));
      })
      .finally(() => {
        if (isMounted) setLoading(false);
      });
    return () => {
      isMounted = false;
    };
  }, []);

  const openDialog = () => {
    setReason("");
    setDialogError(null);
    setDialogOpen(true);
  };

  const closeDialog = () => {
    if (saving) return;
    setDialogOpen(false);
  };

  const confirmChange = async () => {
    const trimmed = reason.trim();
    if (!trimmed) {
      setDialogError("Escribí el motivo del cambio");
      return;
    }
    try {
      setSaving(true);
      setDialogError(null);
      const res = (await api.updateWithdrawalsPause({
        paused: !state.paused,
        reason: trimmed,
      })) as { data?: { withdrawals_pause?: WithdrawalsPauseState } } | null;
      setState(res?.data?.withdrawals_pause ?? EMPTY_STATE);
      setDialogOpen(false);
    } catch (e: unknown) {
      setDialogError(apiErrorText(e, "No se pudo guardar el cambio"));
    } finally {
      setSaving(false);
    }
  };

  const nextPaused = !state.paused;

  return (
    <div
      className={`admin-card p-6 ${state.paused ? "!border-error/60" : ""}`}
      data-testid="withdrawals-pause-card"
    >
      <div className="flex flex-col gap-4 md:flex-row md:items-start md:justify-between">
        <div>
          <h3 className="text-lg font-medium text-t-primary">
            Pausa de emergencia de retiros
          </h3>
          <p className="mt-1 text-sm text-t-muted">
            Con la pausa prendida, los inversores no pueden pedir retiros y el
            panel no deja aprobar los pendientes. Los depósitos siguen
            funcionando. La app le muestra al inversor un aviso de que sus
            fondos están a salvo.
          </p>
        </div>
        {!loading && !error && isSuperadmin && (
          <button
            type="button"
            onClick={openDialog}
            className={
              state.paused
                ? "shrink-0 rounded-lg border border-[rgba(71,151,133,0.45)] bg-[rgba(71,151,133,0.25)] px-4 py-2 text-sm font-medium text-t-primary hover:bg-[rgba(71,151,133,0.35)]"
                : "shrink-0 rounded-lg border border-[rgba(201,108,103,0.35)] bg-[rgba(201,108,103,0.2)] px-4 py-2 text-sm font-medium text-[#c96c67] hover:bg-[rgba(201,108,103,0.3)]"
            }
          >
            {state.paused ? "Reanudar retiros" : "Pausar retiros"}
          </button>
        )}
      </div>

      {loading && <p className="mt-4 text-sm text-t-muted">Cargando…</p>}
      {error && (
        <div className="mt-4 rounded-md bg-error/15 p-3 text-sm text-error">
          {error}
        </div>
      )}

      {!loading && !error && (
        <div
          role="status"
          className={`mt-4 rounded-md p-3 text-sm ${
            state.paused
              ? "bg-error/15 text-error"
              : "bg-success/15 text-success"
          }`}
        >
          <strong>
            {state.paused ? "Retiros pausados" : "Retiros habilitados"}
          </strong>
          {state.changed_by && state.changed_at && (
            <span className="block mt-1 text-t-muted">
              {state.paused ? "Pausados" : "Último cambio"} por{" "}
              {state.changed_by} el {formatDateAR(state.changed_at)}
              {state.reason ? ` · Motivo: ${state.reason}` : ""}
            </span>
          )}
        </div>
      )}

      {!loading && !error && !isSuperadmin && (
        <p className="mt-3 text-xs text-t-dim">
          Solo un Super Admin puede pausar o reanudar los retiros.
        </p>
      )}

      {dialogOpen && (
        <div className="fixed inset-0 z-50 overflow-y-auto">
          <div
            className="fixed inset-0 bg-black/70 backdrop-blur-sm"
            onClick={closeDialog}
          />
          <div className="flex min-h-full items-center justify-center p-4">
            <div
              role="dialog"
              aria-modal="true"
              aria-labelledby="withdrawals-pause-title"
              className="relative w-full max-w-md overflow-hidden rounded-lg admin-card !transition-none border border-[rgba(71,151,133,0.25)]"
            >
              <div className="border-b border-b-default px-6 py-4">
                <h3
                  id="withdrawals-pause-title"
                  className="text-lg font-semibold text-t-primary"
                >
                  {nextPaused ? "¿Pausar los retiros?" : "¿Reanudar los retiros?"}
                </h3>
              </div>
              <div className="space-y-3 px-6 py-4 text-sm text-t-muted">
                <p>
                  {nextPaused
                    ? "Los inversores no van a poder pedir retiros y nadie va a poder aprobar los pendientes hasta que se reanuden. Se avisa por mail a contacto@ y a los Super Admins."
                    : "Los inversores van a poder pedir retiros otra vez y se van a poder aprobar los pendientes. Se avisa por mail a contacto@ y a los Super Admins."}
                </p>
                <label
                  htmlFor="withdrawals-pause-reason"
                  className="block font-medium text-t-primary"
                >
                  Motivo (queda en el registro de actividad)
                </label>
                <textarea
                  id="withdrawals-pause-reason"
                  rows={3}
                  maxLength={REASON_MAX_LENGTH}
                  value={reason}
                  onChange={(e) => setReason(e.target.value)}
                  placeholder={
                    nextPaused
                      ? "Ej.: actividad rara en el admin, revisión de seguridad"
                      : "Ej.: revisión terminada, todo en orden"
                  }
                  className="w-full rounded-lg border border-b-default px-3 py-2 text-sm focus:border-primary focus:outline-none focus:ring-1 focus:ring-primary"
                />
                {dialogError && (
                  <p className="rounded-md bg-error/15 p-2 text-error">
                    {dialogError}
                  </p>
                )}
              </div>
              <div className="flex justify-end gap-3 border-t border-b-default px-6 py-4">
                <button
                  type="button"
                  onClick={closeDialog}
                  disabled={saving}
                  className="rounded-lg border border-[rgba(71,151,133,0.25)] bg-dark-section px-4 py-2 text-sm font-medium text-t-muted hover:bg-primary-dim disabled:opacity-50"
                >
                  Cancelar
                </button>
                <button
                  type="button"
                  onClick={confirmChange}
                  disabled={saving}
                  className={`rounded-lg px-4 py-2 text-sm font-medium disabled:opacity-50 ${
                    nextPaused
                      ? "bg-[rgba(201,108,103,0.2)] text-[#c96c67] border border-[rgba(201,108,103,0.25)] hover:bg-[rgba(201,108,103,0.3)]"
                      : "bg-[rgba(71,151,133,0.2)] text-t-primary border border-[rgba(71,151,133,0.35)] hover:bg-[rgba(71,151,133,0.3)]"
                  }`}
                >
                  {saving
                    ? "Guardando…"
                    : nextPaused
                      ? "Sí, pausar retiros"
                      : "Sí, reanudar retiros"}
                </button>
              </div>
            </div>
          </div>
        </div>
      )}
    </div>
  );
};
