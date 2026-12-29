import { describe, it, expect, vi, beforeEach } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { MemoryRouter, Route, Routes } from "react-router-dom";
import { TwoFactorPage } from "./TwoFactorPage";
import { api } from "../lib/api";

vi.mock("../lib/api", () => ({
  api: {
    getTwoFactorStatus: vi.fn(),
    setupTwoFactor: vi.fn(),
    enableTwoFactor: vi.fn(),
    verifyTwoFactor: vi.fn(),
    signOut: vi.fn(),
  },
}));

const status = (overrides = {}) => ({
  data: {
    email: "admin@test.com",
    enabled: false,
    setupRequired: true,
    verified: false,
    locked: false,
    backupCodesRemaining: 0,
    ...overrides,
  },
});

const renderPage = () =>
  render(
    <MemoryRouter initialEntries={["/two-factor"]}>
      <Routes>
        <Route path="/two-factor" element={<TwoFactorPage />} />
        <Route path="/dashboard" element={<div>Dashboard</div>} />
        <Route path="/login" element={<div>Login page</div>} />
      </Routes>
    </MemoryRouter>,
  );

describe("TwoFactorPage", () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it("walks a new admin through the QR, the first code and the backup codes", async () => {
    const user = userEvent.setup();
    vi.mocked(api.getTwoFactorStatus).mockResolvedValue(status() as never);
    vi.mocked(api.setupTwoFactor).mockResolvedValue({
      data: { secret: "ABCDEFGHIJKLMNOP", qrSvg: "<svg></svg>" },
    } as never);
    vi.mocked(api.enableTwoFactor).mockResolvedValue({
      data: { backupCodes: ["aaaa-bbbb", "cccc-dddd"] },
    } as never);

    renderPage();

    await user.click(
      await screen.findByRole("button", { name: "Mostrar el código QR" }),
    );
    expect(
      await screen.findByAltText("Código QR para la app autenticadora"),
    ).toBeInTheDocument();
    expect(screen.getByText("ABCD EFGH IJKL MNOP")).toBeInTheDocument();

    await user.type(screen.getByLabelText("Código de la app"), "12a3456");
    await user.click(screen.getByRole("button", { name: "Activar" }));
    expect(api.enableTwoFactor).toHaveBeenCalledWith("123456");

    expect(await screen.findByText("aaaa-bbbb")).toBeInTheDocument();
    const enter = screen.getByRole("button", { name: "Entrar al panel" });
    expect(enter).toBeDisabled();
    await user.click(
      screen.getByLabelText("Ya guardé los códigos en un lugar seguro"),
    );
    await user.click(enter);

    expect(await screen.findByText("Dashboard")).toBeInTheDocument();
  });

  it("asks an enrolled admin for the code and enters the panel", async () => {
    const user = userEvent.setup();
    vi.mocked(api.getTwoFactorStatus).mockResolvedValue(
      status({ enabled: true, setupRequired: false }) as never,
    );
    vi.mocked(api.verifyTwoFactor).mockResolvedValue({
      data: { verified: true, usedBackupCode: false, backupCodesRemaining: 10 },
    } as never);

    renderPage();

    await user.type(
      await screen.findByLabelText(
        "Código de 6 números de tu app autenticadora",
      ),
      "654321",
    );
    await user.click(screen.getByRole("button", { name: "Entrar" }));

    expect(api.verifyTwoFactor).toHaveBeenCalledWith({ code: "654321" });
    expect(await screen.findByText("Dashboard")).toBeInTheDocument();
  });

  it("lets the admin use a backup code and says how many are left", async () => {
    const user = userEvent.setup();
    vi.mocked(api.getTwoFactorStatus).mockResolvedValue(
      status({ enabled: true, setupRequired: false }) as never,
    );
    vi.mocked(api.verifyTwoFactor).mockResolvedValue({
      data: { verified: true, usedBackupCode: true, backupCodesRemaining: 9 },
    } as never);

    renderPage();

    await user.click(
      await screen.findByRole("button", {
        name: "No tengo el celular: usar un código de respaldo",
      }),
    );
    await user.type(screen.getByLabelText("Código de respaldo"), "aaaa-bbbb");
    await user.click(screen.getByRole("button", { name: "Entrar" }));

    expect(api.verifyTwoFactor).toHaveBeenCalledWith({
      backup_code: "aaaa-bbbb",
    });
    expect(await screen.findByText(/Te quedan 9/)).toBeInTheDocument();
  });

  it("shows the server message on a wrong code", async () => {
    const user = userEvent.setup();
    vi.mocked(api.getTwoFactorStatus).mockResolvedValue(
      status({ enabled: true, setupRequired: false }) as never,
    );
    vi.mocked(api.verifyTwoFactor).mockRejectedValue(
      new Error(JSON.stringify({ error: "El código no es correcto." })),
    );

    renderPage();

    await user.type(
      await screen.findByLabelText(
        "Código de 6 números de tu app autenticadora",
      ),
      "000000",
    );
    await user.click(screen.getByRole("button", { name: "Entrar" }));

    expect(await screen.findByRole("alert")).toHaveTextContent(
      "El código no es correcto.",
    );
  });

  it("goes to the panel when already verified and to login when signed out", async () => {
    vi.mocked(api.getTwoFactorStatus).mockResolvedValue(
      status({ enabled: true, setupRequired: false, verified: true }) as never,
    );
    renderPage();
    expect(await screen.findByText("Dashboard")).toBeInTheDocument();
  });

  it("sends a signed-out visitor to login", async () => {
    vi.mocked(api.getTwoFactorStatus).mockRejectedValue(
      new Error("Unauthorized"),
    );
    renderPage();
    expect(await screen.findByText("Login page")).toBeInTheDocument();
  });
});
