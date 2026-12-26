import { useEffect, useState } from "react";
import { useNavigate } from "react-router-dom";
import { api } from "../lib/api";
import { Button } from "../components/ui/Button";
import { Input } from "../components/ui/Input";
import { ConfirmDialog } from "../components/ui/ConfirmDialog";
import type { ApiAdmin } from "../types";

export const AdminsPage = () => {
  const navigate = useNavigate();
  const [data, setData] = useState<{ data?: ApiAdmin[] } | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [showForm, setShowForm] = useState(false);
  const [formData, setFormData] = useState({
    email: "",
    name: "",
    role: "ADMIN" as "ADMIN" | "SUPERADMIN",
  });
  const [submitting, setSubmitting] = useState(false);
  const [loggedInEmail, setLoggedInEmail] = useState<string>("");
  const [deleteConfirm, setDeleteConfirm] = useState<{
    isOpen: boolean;
    admin: ApiAdmin | null;
  }>({
    isOpen: false,
    admin: null,
  });

  const fetchAdmins = () => {
    api
      .getAdminAdmins()
      .then((res) => {
        setData(res);
      })
      .catch((e) => {
        setError(e.message);
      });
  };

  useEffect(() => {
    fetchAdmins();
    api
      .getAdminSession()
      .then((res) => {
        setLoggedInEmail(res?.data?.email || "");
      })
      .catch(() => {});
  }, []);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setSubmitting(true);
    try {
      await api.createAdmin(formData);
      setFormData({ email: "", name: "", role: "ADMIN" });
      setShowForm(false);
      fetchAdmins();
    } catch (err: unknown) {
      alert(err instanceof Error ? err.message : "Error al crear admin");
    } finally {
      setSubmitting(false);
    }
  };

  const handleDelete = (admin: ApiAdmin) => {
    if (admin.email === loggedInEmail) {
      alert("No puedes eliminar tu propia cuenta.");
      return;
    }
    setDeleteConfirm({ isOpen: true, admin });
  };

  const confirmDelete = async () => {
    if (!deleteConfirm.admin) return;
    try {
      await api.deleteAdmin(deleteConfirm.admin.id);
      fetchAdmins();
    } catch (err: unknown) {
      alert(err instanceof Error ? err.message : "Error al eliminar admin");
    }
  };

  if (error) return <div className="text-error">{error}</div>;
  if (!data) return <div className="text-t-muted">Cargando...</div>;

  const admins: ApiAdmin[] = data?.data ?? [];

  return (
    <div className="space-y-6">
      <div className="flex items-start justify-between gap-4">
        <div>
          <h1 className="text-3xl font-bold text-t-primary">Admins</h1>
          <p className="text-t-muted mt-1">
            Gestiona los usuarios que pueden acceder al panel.
          </p>
        </div>
        <Button onClick={() => setShowForm(!showForm)} className="shrink-0">
          {showForm ? "Cancelar" : "+ Agregar Admin"}
        </Button>
      </div>

      {showForm && (
        <div className="admin-card p-6">
          <h2 className="text-lg font-semibold text-t-primary mb-4">
            Nuevo Admin
          </h2>
          <form onSubmit={handleSubmit} className="space-y-4">
            <div>
              <label className="block text-sm font-medium text-t-muted mb-1">
                Email *
              </label>
              <Input
                type="email"
                required
                value={formData.email}
                onChange={(e) =>
                  setFormData({ ...formData, email: e.target.value })
                }
                placeholder="admin@ejemplo.com"
              />
            </div>
            <div>
              <label className="block text-sm font-medium text-t-muted mb-1">
                Nombre (opcional)
              </label>
              <Input
                type="text"
                value={formData.name}
                onChange={(e) =>
                  setFormData({ ...formData, name: e.target.value })
                }
                placeholder="Juan Pérez"
              />
            </div>
            <div>
              <label
                htmlFor="admin-role"
                className="block text-sm font-medium text-t-muted mb-1"
              >
                Rol *
              </label>
              <select
                id="admin-role"
                required
                value={formData.role}
                onChange={(e) =>
                  setFormData({
                    ...formData,
                    role: e.target.value as "ADMIN" | "SUPERADMIN",
                  })
                }
                className="w-full rounded-lg border border-b-default px-3 py-2 focus:border-primary focus:outline-none"
              >
                <option value="ADMIN">Admin</option>
                <option value="SUPERADMIN">Super Admin</option>
              </select>
            </div>
            <div className="flex gap-3">
              <Button type="submit" disabled={submitting}>
                {submitting ? "Creando..." : "Crear Admin"}
              </Button>
              <Button
                type="button"
                onClick={() => setShowForm(false)}
                className="bg-dark-section hover:bg-primary-dim"
              >
                Cancelar
              </Button>
            </div>
          </form>
        </div>
      )}

      {/* Mobile: cards */}
      <div className="grid gap-3 px-1 md:hidden">
        {admins.map((a) => (
          <div
            key={a.id}
            className="w-full overflow-hidden admin-card p-4"
          >
            <div className="flex items-start justify-between gap-3">
              <div className="min-w-0 flex-1">
                <p className="truncate text-sm font-semibold text-t-primary">
                  {a.email}
                </p>
                <p className="mt-1 text-sm text-t-muted">{a.name || "-"}</p>
              </div>
              <span
                className={`shrink-0 inline-flex rounded-full px-2 py-1 text-xs font-semibold ${
                  a.role === "SUPERADMIN"
                    ? "bg-info/15 text-info"
                    : "bg-info/15 text-info"
                }`}
              >
                {a.role === "SUPERADMIN" ? "Super Admin" : "Admin"}
              </span>
            </div>
            <div className="mt-3 border-t pt-3 text-xs text-t-muted">
              Notificaciones activas:{" "}
              <span className="font-semibold">
                {(a.notify_deposit_created ? 1 : 0) +
                  (a.notify_withdrawal_created ? 1 : 0)}{" "}
                / 2
              </span>
            </div>
            <div className="mt-3 flex gap-2">
              <button
                onClick={() => navigate(`/admins/${a.id}/edit`)}
                className="rounded p-2 text-primary hover:bg-primary-dim"
                title="Editar"
              >
                <svg
                  className="w-4 h-4"
                  fill="none"
                  stroke="currentColor"
                  viewBox="0 0 24 24"
                >
                  <path
                    strokeLinecap="round"
                    strokeLinejoin="round"
                    strokeWidth={2}
                    d="M15.232 5.232l3.536 3.536m-2.036-5.036a2.5 2.5 0 113.536 3.536L6.5 21.036H3v-3.572L16.732 3.732z"
                  />
                </svg>
              </button>
              <button
                onClick={() => handleDelete(a)}
                disabled={a.email === loggedInEmail}
                className={`p-2 rounded ${
                  a.email === loggedInEmail
                    ? "text-t-dim cursor-not-allowed"
                    : "text-error hover:bg-error/15"
                }`}
                title={
                  a.email === loggedInEmail
                    ? "No puedes eliminar tu propia cuenta"
                    : "Eliminar"
                }
              >
                <svg
                  className="w-4 h-4"
                  fill="none"
                  stroke="currentColor"
                  viewBox="0 0 24 24"
                >
                  <path
                    strokeLinecap="round"
                    strokeLinejoin="round"
                    strokeWidth={2}
                    d="M19 7l-.867 12.142A2 2 0 0116.138 21H7.862a2 2 0 01-1.995-1.858L5 7m5 4v6m4-6v6m1-10V4a1 1 0 00-1-1h-4a1 1 0 00-1 1v3M4 7h16"
                  />
                </svg>
              </button>
            </div>
          </div>
        ))}
      </div>

      {/* Desktop/tablet: table */}
      <div className="hidden md:block admin-card p-6">
        <div className="overflow-x-auto">
          <table className="min-w-full">
            <thead>
              <tr className="text-left text-sm text-t-dim">
                <th className="py-2">Email</th>
                <th className="py-2">Nombre</th>
                <th className="py-2">Rol</th>
                <th className="py-2">Notificaciones</th>
                <th className="py-2">Dos pasos</th>
                <th className="py-2 text-right">Acciones</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-b-default">
              {admins.map((a) => (
                <tr key={a.id} className="text-sm">
                  <td className="py-2 font-medium">{a.email}</td>
                  <td className="py-2">{a.name || "-"}</td>
                  <td className="py-2">
                    <span
                      className={`inline-flex rounded-full px-2 py-1 text-xs font-semibold ${
                        a.role === "SUPERADMIN"
                          ? "bg-info/15 text-info"
                          : "bg-info/15 text-info"
                      }`}
                    >
                      {a.role === "SUPERADMIN" ? "Super Admin" : "Admin"}
                    </span>
                  </td>
                  <td className="py-2 text-t-muted">
                    {(a.notify_deposit_created ? 1 : 0) +
                      (a.notify_withdrawal_created ? 1 : 0)}{" "}
                    / 2 activas
                  </td>
                  <td className="py-2 text-xs">
                    {a.two_factor_enabled ? (
                      <span className="text-success">Activada</span>
                    ) : (
                      <span className="text-warning">Sin activar</span>
                    )}
                  </td>
                  <td className="py-2 text-right">
                    <div className="flex gap-2 justify-end">
                      <button
                        onClick={() => navigate(`/admins/${a.id}/edit`)}
                        className="rounded p-2 text-primary hover:bg-primary-dim"
                        title="Editar"
                      >
                        <svg
                          className="w-4 h-4"
                          fill="none"
                          stroke="currentColor"
                          viewBox="0 0 24 24"
                        >
                          <path
                            strokeLinecap="round"
                            strokeLinejoin="round"
                            strokeWidth={2}
                            d="M15.232 5.232l3.536 3.536m-2.036-5.036a2.5 2.5 0 113.536 3.536L6.5 21.036H3v-3.572L16.732 3.732z"
                          />
                        </svg>
                      </button>
                      <button
                        onClick={() => handleDelete(a)}
                        disabled={a.email === loggedInEmail}
                        className={`p-2 rounded ${
                          a.email === loggedInEmail
                            ? "text-t-dim cursor-not-allowed"
                            : "text-error hover:bg-error/15"
                        }`}
                        title={
                          a.email === loggedInEmail
                            ? "No puedes eliminar tu propia cuenta"
                            : "Eliminar"
                        }
                      >
                        <svg
                          className="w-4 h-4"
                          fill="none"
                          stroke="currentColor"
                          viewBox="0 0 24 24"
                        >
                          <path
                            strokeLinecap="round"
                            strokeLinejoin="round"
                            strokeWidth={2}
                            d="M19 7l-.867 12.142A2 2 0 0116.138 21H7.862a2 2 0 01-1.995-1.858L5 7m5 4v6m4-6v6m1-10V4a1 1 0 00-1-1h-4a1 1 0 00-1 1v3M4 7h16"
                          />
                        </svg>
                      </button>
                    </div>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </div>

      <ConfirmDialog
        isOpen={deleteConfirm.isOpen}
        onClose={() => setDeleteConfirm({ isOpen: false, admin: null })}
        onConfirm={confirmDelete}
        title="Eliminar Administrador"
        message={
          deleteConfirm.admin ? (
            <>
              ¿Estás seguro de eliminar a{" "}
              <span className="font-semibold">{deleteConfirm.admin.email}</span>
              ?
              <br />
              <span className="text-error">
                Esta acción no se puede deshacer.
              </span>
            </>
          ) : (
            ""
          )
        }
        confirmText="Eliminar"
        cancelText="Cancelar"
        confirmVariant="danger"
      />
    </div>
  );
};
