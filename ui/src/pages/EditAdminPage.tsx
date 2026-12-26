import { useEffect, useState } from "react";
import { useNavigate, useParams } from "react-router-dom";
import { api } from "../lib/api";
import type { ApiAdmin } from "../types";
import { Button } from "../components/ui/Button";
import { Input } from "../components/ui/Input";
import { ConfirmDialog } from "../components/ui/ConfirmDialog";
import { BackupCodesPanel } from "../components/BackupCodesPanel";

const apiErrorText = (e: unknown, fallback: string) => {
  const message = e instanceof Error ? e.message : "";
  try {
    const parsed = JSON.parse(message);
    if (parsed?.error) return String(parsed.error);
  } catch {
    // no es JSON
  }
  return fallback;
};

type TwoFactorCardProps = {
  adminId: string;
  enabled: boolean;
  isSelf: boolean;
  canReset: boolean;
  onReset: () => void;
};

// Estado de la verificación en dos pasos. Un Super Admin la reinicia a otro
// admin que perdió el celular; cada uno genera sus códigos de respaldo nuevos.
const TwoFactorCard = ({
  adminId,
  enabled,
  isSelf,
  canReset,
  onReset,
}: TwoFactorCardProps) => {
  const [confirmOpen, setConfirmOpen] = useState(false);
  const [message, setMessage] = useState<string | null>(null);
  const [code, setCode] = useState("");
  const [codes, setCodes] = useState<string[]>([]);
  const [busy, setBusy] = useState(false);

  const reset = async () => {
    setBusy(true);
    setMessage(null);
    try {
      await api.resetAdminTwoFactor(adminId);
      setMessage(
        "Listo. La próxima vez que entre, va a activar la verificación con su celular.",
      );
      onReset();
    } catch (e) {
      setMessage(apiErrorText(e, "No se pudo reiniciar la verificación."));
    } finally {
      setBusy(false);
    }
  };

  const regenerate = async (e: React.FormEvent) => {
    e.preventDefault();
    setBusy(true);
    setMessage(null);
    try {
      const res = (await api.regenerateBackupCodes(code)) as {
        data: { backupCodes: string[] };
      };
      setCodes(res.data.backupCodes);
      setCode("");
    } catch (err) {
      setMessage(apiErrorText(err, "No se pudieron generar los códigos."));
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="admin-card p-6 space-y-3">
      <div className="flex items-center justify-between gap-3">
        <p className="text-sm font-semibold text-t-primary">
          Verificación en dos pasos
        </p>
        <span
          className={`text-xs ${enabled ? "text-success" : "text-warning"}`}
        >
          {enabled ? "Activada" : "Sin activar"}
        </span>
      </div>
      <p className="text-xs text-t-dim">
        Para entrar al panel se pide, además de Google, el código de una app
        autenticadora en el celular.
        {enabled ? "" : " Se activa la próxima vez que este admin entre."}
      </p>

      {enabled && canReset && !isSelf ? (
        <Button
          type="button"
          variant="destructive"
          size="sm"
          disabled={busy}
          onClick={() => setConfirmOpen(true)}
        >
          Reiniciar verificación (perdió el celular)
        </Button>
      ) : null}

      {enabled && isSelf ? (
        <form onSubmit={regenerate} className="space-y-2">
          <label
            htmlFor="regenerate-code"
            className="block text-xs text-t-muted"
          >
            Códigos de respaldo nuevos (los anteriores dejan de servir). Escribí
            el código de tu app:
          </label>
          <div className="flex gap-2">
            <Input
              id="regenerate-code"
              inputMode="numeric"
              autoComplete="one-time-code"
              maxLength={6}
              value={code}
              onChange={(e) => setCode(e.target.value.replace(/\D/g, ""))}
              placeholder="123456"
            />
            <Button
              type="submit"
              size="sm"
              disabled={busy || code.length !== 6}
            >
              Generar
            </Button>
          </div>
        </form>
      ) : null}

      {codes.length > 0 ? <BackupCodesPanel codes={codes} /> : null}
      {message ? <p className="text-sm text-t-muted">{message}</p> : null}

      <ConfirmDialog
        isOpen={confirmOpen}
        onClose={() => setConfirmOpen(false)}
        onConfirm={reset}
        title="Reiniciar verificación en dos pasos"
        message="Usalo solo si este admin perdió el celular y sus códigos de respaldo. La próxima vez que entre va a tener que activarla de nuevo, y le llega un mail avisando."
        confirmText="Reiniciar"
      />
    </div>
  );
};

const WinbitCheckbox = ({
  checked,
  onChange,
}: {
  checked: boolean;
  onChange: (next: boolean) => void;
}) => {
  return (
    <span className="relative inline-flex h-4 w-4 items-center justify-center">
      <input
        type="checkbox"
        checked={checked}
        onChange={(e) => onChange(e.target.checked)}
        className="peer sr-only"
      />
      <span className="h-4 w-4 rounded border border-b-default bg-dark-card peer-checked:border-primary peer-checked:bg-primary peer-focus:outline-none peer-focus:ring-2 peer-focus:ring-primary/40" />
      <svg
        aria-hidden
        viewBox="0 0 20 20"
        className="pointer-events-none absolute h-3 w-3 text-dark-bg opacity-0 peer-checked:opacity-100"
        fill="currentColor"
      >
        <path
          fillRule="evenodd"
          d="M16.704 5.29a1 1 0 010 1.414l-7.5 7.5a1 1 0 01-1.414 0l-3.5-3.5a1 1 0 011.414-1.414l2.793 2.793 6.793-6.793a1 1 0 011.414 0z"
          clipRule="evenodd"
        />
      </svg>
    </span>
  );
};

export const EditAdminPage = () => {
  const { id } = useParams<{ id: string }>();
  const navigate = useNavigate();
  const [loading, setLoading] = useState(true);
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [form, setForm] = useState({
    email: "",
    name: "",
    role: "ADMIN" as "ADMIN" | "SUPERADMIN",
    notify_deposit_created: true,
    notify_withdrawal_created: true,
  });
  const [savedEmail, setSavedEmail] = useState("");
  const [twoFactorEnabled, setTwoFactorEnabled] = useState(false);
  const [viewer, setViewer] = useState<{
    email: string;
    superadmin: boolean;
  } | null>(null);

  useEffect(() => {
    api
      .getAdminSession()
      .then((res) => {
        const data = (res as { data?: { email: string; superadmin: boolean } })
          ?.data;
        if (data) setViewer(data);
      })
      .catch(() => {});
  }, []);

  useEffect(() => {
    api
      .getAdminAdmins()
      .then((res) => {
        const adm = (res?.data as ApiAdmin[] | undefined)?.find(
          (a) => String(a.id) === id,
        );
        if (!adm) {
          setError("Admin no encontrado");
          return;
        }
        setForm({
          email: adm.email || "",
          name: adm.name || "",
          role: (adm.role || "ADMIN") as "ADMIN" | "SUPERADMIN",
          notify_deposit_created: adm.notify_deposit_created ?? true,
          notify_withdrawal_created: adm.notify_withdrawal_created ?? true,
        });
        setSavedEmail(adm.email || "");
        setTwoFactorEnabled(Boolean(adm.two_factor_enabled));
      })
      .catch((e) => setError(e.message || "Error al cargar admin"))
      .finally(() => setLoading(false));
  }, [id]);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!id) return;
    setSubmitting(true);
    try {
      await api.updateAdmin(id, form);
      navigate("/admins");
    } catch (err: unknown) {
      alert(err instanceof Error ? err.message : "Error al actualizar admin");
    } finally {
      setSubmitting(false);
    }
  };

  if (loading) return <div className="text-t-muted">Cargando...</div>;
  if (error) return <div className="text-error">{error}</div>;

  return (
    <div className="max-w-2xl mx-auto space-y-6">
      <div className="flex items-center gap-4">
        <button
          onClick={() => navigate("/admins")}
          className="text-t-dim hover:text-t-muted"
        >
          <svg
            className="w-5 h-5"
            fill="none"
            stroke="currentColor"
            viewBox="0 0 24 24"
          >
            <path
              strokeLinecap="round"
              strokeLinejoin="round"
              strokeWidth={2}
              d="M15 19l-7-7 7-7"
            />
          </svg>
        </button>
        <h1 className="text-2xl font-bold text-t-primary">Editar Admin</h1>
      </div>

      <div className="admin-card p-6">
        <form onSubmit={handleSubmit} className="space-y-5">
          <div>
            <label className="block text-sm font-medium text-t-muted mb-1">
              Email *
            </label>
            <Input
              type="email"
              required
              value={form.email}
              onChange={(e) => setForm({ ...form, email: e.target.value })}
            />
          </div>

          <div>
            <label className="block text-sm font-medium text-t-muted mb-1">
              Nombre
            </label>
            <Input
              type="text"
              value={form.name}
              onChange={(e) => setForm({ ...form, name: e.target.value })}
            />
          </div>

          <div>
            <label
              htmlFor="admin-edit-role"
              className="block text-sm font-medium text-t-muted mb-1"
            >
              Rol *
            </label>
            <select
              id="admin-edit-role"
              required
              value={form.role}
              onChange={(e) =>
                setForm({
                  ...form,
                  role: e.target.value as "ADMIN" | "SUPERADMIN",
                })
              }
              className="w-full rounded-lg border border-b-default px-3 py-2 focus:border-primary focus:outline-none"
            >
              <option value="ADMIN">Admin</option>
              <option value="SUPERADMIN">Super Admin</option>
            </select>
          </div>

          <div className="rounded-lg border border-b-default p-4">
            <p className="text-sm font-semibold text-t-primary">
              Notificaciones
            </p>
            <p className="mt-1 text-xs text-t-dim">
              Actualmente hay 2 tipos configurables por admin.
            </p>
            <div className="mt-3 space-y-2">
              <label className="flex items-center gap-2 text-sm cursor-pointer">
                <WinbitCheckbox
                  checked={form.notify_deposit_created}
                  onChange={(next) =>
                    setForm({ ...form, notify_deposit_created: next })
                  }
                />
                <span className="text-t-muted">
                  Nueva solicitud de depósito
                </span>
              </label>
              <label className="flex items-center gap-2 text-sm cursor-pointer">
                <WinbitCheckbox
                  checked={form.notify_withdrawal_created}
                  onChange={(next) =>
                    setForm({ ...form, notify_withdrawal_created: next })
                  }
                />
                <span className="text-t-muted">Nueva solicitud de retiro</span>
              </label>
            </div>
          </div>

          <div className="flex gap-3 pt-2">
            <Button type="submit" disabled={submitting}>
              {submitting ? "Guardando..." : "Guardar cambios"}
            </Button>
            <Button
              type="button"
              onClick={() => navigate("/admins")}
              className="bg-dark-section hover:bg-primary-dim"
            >
              Cancelar
            </Button>
          </div>
        </form>
      </div>

      {id ? (
        <TwoFactorCard
          adminId={id}
          enabled={twoFactorEnabled}
          isSelf={
            Boolean(viewer?.email) &&
            viewer?.email.toLowerCase() === savedEmail.toLowerCase()
          }
          canReset={Boolean(viewer?.superadmin)}
          onReset={() => setTwoFactorEnabled(false)}
        />
      ) : null}
    </div>
  );
};
