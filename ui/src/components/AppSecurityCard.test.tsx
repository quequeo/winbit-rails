import { describe, it, expect, vi, beforeEach } from "vitest";
import { render, screen } from "@testing-library/react";
import { AppSecurityCard } from "./AppSecurityCard";
import { api } from "../lib/api";

vi.mock("../lib/api", () => ({
  api: {
    getAppSecurity: vi.fn(),
  },
}));

describe("AppSecurityCard", () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it("shows how many old-app requests are still coming", async () => {
    vi.mocked(api.getAppSecurity).mockResolvedValue({
      data: {
        tokenRequired: false,
        googleLoginConfigured: false,
        activeSessions: 5,
        investorsWithSession: 4,
        legacyCalls: {
          days: 7,
          totalCalls: 12,
          emails: 3,
          lastCalledAt: "2026-12-26T15:00:00Z",
        },
      },
    });

    render(<AppSecurityCard />);

    expect(
      await screen.findByText("Seguridad de la app del inversor"),
    ).toBeInTheDocument();
    expect(screen.getByText("12")).toBeInTheDocument();
    expect(screen.getByText(/de 3 inversores/)).toBeInTheDocument();
    expect(
      screen.getByText("falta configurar FIREBASE_PROJECT_ID en el servidor"),
    ).toBeInTheDocument();
    expect(screen.getByText("abierta (modo convivencia)")).toBeInTheDocument();
  });

  it("shows the closed door", async () => {
    vi.mocked(api.getAppSecurity).mockResolvedValue({
      data: {
        tokenRequired: true,
        googleLoginConfigured: true,
        activeSessions: 1,
        investorsWithSession: 1,
        legacyCalls: { days: 7, totalCalls: 0, emails: 0, lastCalledAt: null },
      },
    });

    render(<AppSecurityCard />);

    expect(await screen.findByText("cerrada")).toBeInTheDocument();
    expect(screen.getByText("entrega llave")).toBeInTheDocument();
  });

  it("renders nothing when the summary cannot be read", async () => {
    vi.mocked(api.getAppSecurity).mockRejectedValue(new Error("boom"));

    const { container } = render(<AppSecurityCard />);

    await Promise.resolve();
    expect(container).toBeEmptyDOMElement();
  });
});
