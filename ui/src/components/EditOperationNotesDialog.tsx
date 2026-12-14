import { useEffect, useState } from "react";
import { api } from "../lib/api";
import { formatDateAR } from "../lib/formatters";
import { Button } from "./ui/Button";

type Props = {
  operation: { id: string; operationDate: string; notes?: string | null } | null;
  onClose: () => void;
  onSaved: (notes: string | null) => void;
};

/**
 * Edita solo las observaciones de una operación ya cargada.
 * No toca la operativa diaria ni el capital de los inversores.
 */
export const EditOperationNotesDialog = ({ operation, onClose, onSaved }: Props) => {
  const [notes, setNotes] = useState("");
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    setNotes(operation?.notes ?? "");
    setError(null);
  }, [operation]);

  if (!operation) return null;

  const save = async () => {
    try {
      setSaving(true);
      setError(null);
      const res = (await api.updateStrategyOperationNotes(operation.id, notes)) as {
        data?: { notes?: string | null };
      };
      onSaved(res?.data?.notes ?? null);
      onClose();
    } catch (e: unknown) {
      setError(e instanceof Error ? e.message : "No se pudieron guardar las observaciones");
    } finally {
      setSaving(false);
    }
  };

  return (
    <div className="fixed inset-0 z-50 overflow-y-auto">
      <div className="fixed inset-0 bg-black/70 transition-opacity" onClick={onClose} />
      <div className="flex min-h-full items-center justify-center p-4">
        <div
          role="dialog"
          aria-labelledby="edit-notes-title"
          className="relative w-full max-w-lg overflow-hidden admin-card"
        >
          <div className="border-b border-b-default px-6 py-4">
            <h3 id="edit-notes-title" className="text-lg font-semibold text-t-primary">
              Observaciones de la operación
            </h3>
            <p className="mt-1 text-sm text-t-muted">
              {formatDateAR(operation.operationDate, { time: false })}. Solo se guardan
              las observaciones: la operativa y el capital de los inversores no cambian.
            </p>
          </div>
          <div className="space-y-2 px-6 py-4">
            <label className="text-sm font-medium text-t-muted" htmlFor="edit-notes-text">
              Observaciones
            </label>
            <textarea
              id="edit-notes-text"
              value={notes}
              onChange={(e) => setNotes(e.target.value)}
              rows={6}
              autoFocus
              className="w-full rounded-md border border-[rgba(71,151,133,0.25)] bg-[#111513] px-3 py-2 text-sm text-t-primary focus:border-primary focus:outline-none"
              placeholder="Setup, contexto, etc."
            />
            {error ? <p className="text-sm text-error">{error}</p> : null}
          </div>
          <div className="flex justify-end gap-3 border-t border-b-default px-6 py-4">
            <Button type="button" variant="outline" onClick={onClose} disabled={saving}>
              Cancelar
            </Button>
            <Button type="button" onClick={() => void save()} disabled={saving}>
              {saving ? "Guardando…" : "Guardar observaciones"}
            </Button>
          </div>
        </div>
      </div>
    </div>
  );
};
