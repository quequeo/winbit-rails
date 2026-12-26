import { useEffect, useState } from "react";
import { api } from "../lib/api";

type AppSecurity = {
  tokenRequired: boolean;
  googleLoginConfigured: boolean;
  activeSessions: number;
  investorsWithSession: number;
  legacyCalls: {
    days: number;
    totalCalls: number;
    emails: number;
    lastCalledAt: string | null;
  };
};

const formatDateTime = (iso: string) => {
  const d = new Date(iso);
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${pad(d.getDate())}/${pad(d.getMonth() + 1)}/${d.getFullYear()} ${pad(d.getHours())}:${pad(d.getMinutes())}`;
};

// Estado del pasaje a sesiones con llave en la app del inversor: cuántos
// pedidos siguen llegando con la app vieja (sin llave) y si la puerta vieja
// ya está cerrada.
export const AppSecurityCard = () => {
  const [data, setData] = useState<AppSecurity | null>(null);

  useEffect(() => {
    let cancelled = false;
    const load = async () => {
      try {
        const res = (await api.getAppSecurity()) as { data?: AppSecurity } | null;
        if (!cancelled && res?.data) setData(res.data);
      } catch {
        // Si no se puede leer, la tarjeta no se muestra.
      }
    };
    load();
    return () => {
      cancelled = true;
    };
  }, []);

  if (!data) return null;

  const { legacyCalls } = data;

  return (
    <div className="admin-card p-6 space-y-3">
      <h2 className="text-lg font-semibold text-t-primary">
        Seguridad de la app del inversor
      </h2>
      <ul className="space-y-2 text-sm text-t-muted">
        <li>
          Pedidos con la versión vieja de la app (sin llave), últimos{" "}
          {legacyCalls.days} días:{" "}
          <strong className="text-t-primary">{legacyCalls.totalCalls}</strong>
          {legacyCalls.totalCalls > 0 && (
            <>
              {" "}
              de {legacyCalls.emails}{" "}
              {legacyCalls.emails === 1 ? "inversor" : "inversores"}
              {legacyCalls.lastCalledAt &&
                ` (el último: ${formatDateTime(legacyCalls.lastCalledAt)})`}
            </>
          )}
          .
        </li>
        <li>
          Sesiones abiertas con la versión nueva:{" "}
          <strong className="text-t-primary">{data.activeSessions}</strong>, de{" "}
          {data.investorsWithSession}{" "}
          {data.investorsWithSession === 1 ? "inversor" : "inversores"}.
        </li>
        <li>
          Ingreso con Google:{" "}
          {data.googleLoginConfigured ? (
            <span className="text-success">entrega llave</span>
          ) : (
            <span className="text-warning">
              falta configurar FIREBASE_PROJECT_ID en el servidor
            </span>
          )}
          .
        </li>
        <li>
          Puerta vieja (pedidos por mail sin llave):{" "}
          {data.tokenRequired ? (
            <span className="text-success">cerrada</span>
          ) : (
            <span className="text-warning">abierta (modo convivencia)</span>
          )}
          .
        </li>
      </ul>
    </div>
  );
};
