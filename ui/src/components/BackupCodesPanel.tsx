import { useState } from "react";
import { Button } from "./ui/Button";

type Props = {
  codes: string[];
  email?: string;
};

// Códigos de respaldo de un solo uso: se muestran una única vez.
export const BackupCodesPanel = ({ codes, email }: Props) => {
  const [copied, setCopied] = useState(false);
  const text = [
    `Winbit Admin — códigos de respaldo${email ? ` de ${email}` : ""}`,
    "Cada código sirve una sola vez.",
    "",
    ...codes,
  ].join("\n");

  const copy = async () => {
    try {
      await navigator.clipboard?.writeText(text);
      setCopied(true);
    } catch {
      setCopied(false);
    }
  };

  const download = () => {
    const url = URL.createObjectURL(new Blob([text], { type: "text/plain" }));
    const link = document.createElement("a");
    link.href = url;
    link.download = "winbit-admin-codigos-de-respaldo.txt";
    link.click();
    URL.revokeObjectURL(url);
  };

  return (
    <div className="rounded-lg border border-b-default p-4">
      <p className="text-sm text-t-muted">
        Guardalos fuera del celular (impresos o en tu gestor de contraseñas). Si
        un día no tenés el celular, entrás con uno de estos. Cada uno sirve una
        sola vez y no los vas a volver a ver.
      </p>
      <ul
        aria-label="Códigos de respaldo"
        className="mt-3 grid grid-cols-2 gap-2 font-mono text-sm text-t-primary"
      >
        {codes.map((code) => (
          <li
            key={code}
            className="rounded bg-dark-section px-2 py-1 text-center"
          >
            {code}
          </li>
        ))}
      </ul>
      <div className="mt-3 flex flex-wrap gap-2">
        <Button type="button" variant="outline" size="sm" onClick={copy}>
          {copied ? "Copiados" : "Copiar"}
        </Button>
        <Button type="button" variant="outline" size="sm" onClick={download}>
          Descargar .txt
        </Button>
      </div>
    </div>
  );
};
