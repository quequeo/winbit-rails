import { useEffect, useState } from "react";
import type { FormEvent } from "react";
import { useNavigate } from "react-router-dom";
import { api } from "../lib/api";
import type { ApiTwoFactorStatus } from "../types";
import { Button } from "../components/ui/Button";
import { Input } from "../components/ui/Input";
import { BackupCodesPanel } from "../components/BackupCodesPanel";
import logo from "../assets/winbit-logo.png";

type Step = "loading" | "intro" | "scan" | "codes" | "verify" | "low-codes";

type Setup = { secret: string; qrSvg: string };

const errorText = (e: unknown, fallback: string) => {
  const message = e instanceof Error ? e.message : "";
  try {
    const parsed = JSON.parse(message);
    if (parsed?.error) return String(parsed.error);
  } catch {
    // no es JSON
  }
  return fallback;
};

const groupSecret = (secret: string) =>
  secret.match(/.{1,4}/g)?.join(" ") ?? "";

export const TwoFactorPage = () => {
  const navigate = useNavigate();
  const [step, setStep] = useState<Step>("loading");
  const [status, setStatus] = useState<ApiTwoFactorStatus | null>(null);
  const [setup, setSetup] = useState<Setup | null>(null);
  const [codes, setCodes] = useState<string[]>([]);
  const [code, setCode] = useState("");
  const [useBackup, setUseBackup] = useState(false);
  const [saved, setSaved] = useState(false);
  const [remaining, setRemaining] = useState(0);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    let active = true;
    api
      .getTwoFactorStatus()
      .then((res) => {
        if (!active) return;
        const data = (res as { data: ApiTwoFactorStatus }).data;
        if (data.verified) {
          navigate("/dashboard", { replace: true });
          return;
        }
        setStatus(data);
        setStep(data.setupRequired ? "intro" : "verify");
      })
      .catch((e) => {
        if (!active) return;
        if (e?.message === "Unauthorized") {
          navigate("/login", { replace: true });
          return;
        }
        setError("No se pudo cargar. Recargá la página.");
        setStep("verify");
      });
    return () => {
      active = false;
    };
  }, [navigate]);

  const goToPanel = () => navigate("/dashboard", { replace: true });

  const startSetup = async () => {
    setBusy(true);
    setError(null);
    try {
      const res = (await api.setupTwoFactor()) as { data: Setup };
      setSetup(res.data);
      setStep("scan");
    } catch (e) {
      setError(errorText(e, "No se pudo generar el código QR."));
    } finally {
      setBusy(false);
    }
  };

  const enable = async (e: FormEvent) => {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const res = (await api.enableTwoFactor(code.trim())) as {
        data: { backupCodes: string[] };
      };
      setCodes(res.data.backupCodes);
      setCode("");
      setStep("codes");
    } catch (err) {
      setError(errorText(err, "No se pudo activar. Probá de nuevo."));
    } finally {
      setBusy(false);
    }
  };

  const verify = async (e: FormEvent) => {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const body = useBackup
        ? { backup_code: code.trim() }
        : { code: code.trim() };
      const res = (await api.verifyTwoFactor(body)) as {
        data: { usedBackupCode: boolean; backupCodesRemaining: number };
      };
      if (res.data.usedBackupCode) {
        setRemaining(res.data.backupCodesRemaining);
        setStep("low-codes");
      } else {
        goToPanel();
      }
    } catch (err) {
      setError(errorText(err, "No se pudo verificar. Probá de nuevo."));
    } finally {
      setBusy(false);
    }
  };

  const signOut = async () => {
    try {
      await api.signOut();
    } finally {
      navigate("/login", { replace: true });
    }
  };

  return (
    <div className="min-h-screen flex items-center justify-center px-4 py-10">
      <div className="w-full max-w-md rounded-xl admin-card border border-[rgba(71,151,133,0.25)] p-8">
        <img src={logo} alt="Winbit" className="h-12 w-auto" />
        <h1 className="mt-6 text-2xl text-t-primary">
          Verificación en dos pasos
        </h1>
        {status?.email ? (
          <p className="text-sm text-t-muted mt-1">{status.email}</p>
        ) : null}

        {step === "loading" ? (
          <p className="mt-6 text-sm text-t-muted">Cargando...</p>
        ) : null}

        {step === "intro" ? (
          <div className="mt-6 space-y-4 text-sm text-t-muted">
            <p>
              Para entrar al panel, además de Google, vas a usar un código de 6
              números que cambia cada 30 segundos y lo genera una app en tu
              celular. Se configura una sola vez.
            </p>
            <ol className="list-decimal space-y-1 pl-5">
              <li>
                Instalá en el celular Google Authenticator (o Microsoft
                Authenticator).
              </li>
              <li>Escaneá con la app el código QR que vas a ver.</li>
              <li>Escribí acá el código que te muestra la app.</li>
            </ol>
            <Button className="w-full" onClick={startSetup} disabled={busy}>
              {busy ? "Generando..." : "Mostrar el código QR"}
            </Button>
          </div>
        ) : null}

        {step === "scan" && setup ? (
          <form onSubmit={enable} className="mt-6 space-y-4">
            <div className="flex justify-center rounded-lg bg-white p-3">
              <img
                src={`data:image/svg+xml;utf8,${encodeURIComponent(setup.qrSvg)}`}
                alt="Código QR para la app autenticadora"
                className="h-48 w-48"
              />
            </div>
            <p className="text-xs text-t-dim">
              ¿No podés escanearlo? En la app elegí “Ingresar una clave” y
              escribí:{" "}
              <span className="font-mono text-t-muted">
                {groupSecret(setup.secret)}
              </span>
            </p>
            <label
              htmlFor="two-factor-code"
              className="block text-sm font-medium text-t-muted"
            >
              Código de la app
            </label>
            <Input
              id="two-factor-code"
              inputMode="numeric"
              autoComplete="one-time-code"
              maxLength={6}
              value={code}
              onChange={(e) => setCode(e.target.value.replace(/\D/g, ""))}
              placeholder="123456"
            />
            <Button
              type="submit"
              className="w-full"
              disabled={busy || code.length !== 6}
            >
              {busy ? "Activando..." : "Activar"}
            </Button>
          </form>
        ) : null}

        {step === "codes" ? (
          <div className="mt-6 space-y-4">
            <p className="text-sm text-success">
              Listo, la verificación quedó activada.
            </p>
            <BackupCodesPanel codes={codes} email={status?.email} />
            <label className="flex items-center gap-2 text-sm text-t-muted cursor-pointer">
              <input
                type="checkbox"
                checked={saved}
                onChange={(e) => setSaved(e.target.checked)}
              />
              Ya guardé los códigos en un lugar seguro
            </label>
            <Button className="w-full" onClick={goToPanel} disabled={!saved}>
              Entrar al panel
            </Button>
          </div>
        ) : null}

        {step === "verify" ? (
          <form onSubmit={verify} className="mt-6 space-y-4">
            <label
              htmlFor="two-factor-code"
              className="block text-sm font-medium text-t-muted"
            >
              {useBackup
                ? "Código de respaldo"
                : "Código de 6 números de tu app autenticadora"}
            </label>
            {useBackup ? (
              <Input
                id="two-factor-code"
                autoComplete="off"
                value={code}
                onChange={(e) => setCode(e.target.value)}
                placeholder="abcd-efgh"
              />
            ) : (
              <Input
                id="two-factor-code"
                inputMode="numeric"
                autoComplete="one-time-code"
                maxLength={6}
                value={code}
                onChange={(e) => setCode(e.target.value.replace(/\D/g, ""))}
                placeholder="123456"
              />
            )}
            <Button
              type="submit"
              className="w-full"
              disabled={
                busy || (useBackup ? code.trim().length < 8 : code.length !== 6)
              }
            >
              {busy ? "Verificando..." : "Entrar"}
            </Button>
            <button
              type="button"
              className="text-xs text-t-dim underline hover:text-t-muted"
              onClick={() => {
                setUseBackup(!useBackup);
                setCode("");
                setError(null);
              }}
            >
              {useBackup
                ? "Usar el código de la app"
                : "No tengo el celular: usar un código de respaldo"}
            </button>
          </form>
        ) : null}

        {step === "low-codes" ? (
          <div className="mt-6 space-y-4 text-sm text-t-muted">
            <p>
              Entraste con un código de respaldo. Te quedan {remaining}. Si
              perdiste el celular, pedile a un Super Admin que reinicie tu
              verificación para configurarla en el celular nuevo.
            </p>
            <Button className="w-full" onClick={goToPanel}>
              Entrar al panel
            </Button>
          </div>
        ) : null}

        {error ? (
          <p role="alert" className="mt-4 text-sm text-error">
            {error}
          </p>
        ) : null}

        <button
          type="button"
          onClick={signOut}
          className="mt-6 text-xs text-t-dim hover:text-t-muted"
        >
          Salir
        </button>
      </div>
    </div>
  );
};
