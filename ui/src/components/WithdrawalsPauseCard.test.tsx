import { describe, it, expect, vi, beforeEach } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { WithdrawalsPauseCard } from "./WithdrawalsPauseCard";
import { api } from "../lib/api";

vi.mock("../lib/api", () => ({
  api: {
    getAdminSettings: vi.fn(),
    getAdminSession: vi.fn(),
    updateWithdrawalsPause: vi.fn(),
  },
}));

const enabledState = {
  paused: false,
  reason: null,
  changed_at: null,
  changed_by: null,
};

const pausedState = {
  paused: true,
  reason: "Actividad rara",
  changed_at: "2026-12-29T15:00:00-03:00",
  changed_by: "super@test.com",
};

const mockSession = (superadmin: boolean) =>
  vi.mocked(api.getAdminSession).mockResolvedValue({
    data: { email: "x@test.com", superadmin },
  });

describe("WithdrawalsPauseCard", () => {
  beforeEach(() => {
    vi.clearAllMocks();
    vi.mocked(api.getAdminSettings).mockResolvedValue({
      data: { withdrawals_pause: enabledState },
    });
  });

  it("muestra que los retiros están habilitados", async () => {
    mockSession(true);
    render(<WithdrawalsPauseCard />);

    expect(await screen.findByText("Retiros habilitados")).toBeInTheDocument();
    expect(
      await screen.findByRole("button", { name: "Pausar retiros" }),
    ).toBeInTheDocument();
  });

  it("un Admin común ve el estado pero no el botón", async () => {
    mockSession(false);
    render(<WithdrawalsPauseCard />);

    expect(
      await screen.findByText(/Solo un Super Admin puede pausar/),
    ).toBeInTheDocument();
    expect(
      screen.queryByRole("button", { name: "Pausar retiros" }),
    ).not.toBeInTheDocument();
  });

  it("pide motivo antes de pausar y muestra el nuevo estado", async () => {
    mockSession(true);
    vi.mocked(api.updateWithdrawalsPause).mockResolvedValue({
      data: { withdrawals_pause: pausedState },
    });
    const user = userEvent.setup();
    render(<WithdrawalsPauseCard />);

    await user.click(
      await screen.findByRole("button", { name: "Pausar retiros" }),
    );
    expect(
      await screen.findByRole("dialog", { name: "¿Pausar los retiros?" }),
    ).toBeInTheDocument();

    await user.click(screen.getByRole("button", { name: "Sí, pausar retiros" }));
    expect(
      await screen.findByText("Escribí el motivo del cambio"),
    ).toBeInTheDocument();
    expect(api.updateWithdrawalsPause).not.toHaveBeenCalled();

    await user.type(screen.getByLabelText(/Motivo/), "Actividad rara");
    await user.click(screen.getByRole("button", { name: "Sí, pausar retiros" }));

    expect(api.updateWithdrawalsPause).toHaveBeenCalledWith({
      paused: true,
      reason: "Actividad rara",
    });
    expect(await screen.findByText("Retiros pausados")).toBeInTheDocument();
    expect(screen.getByText(/super@test.com/)).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Reanudar retiros" }),
    ).toBeInTheDocument();
    expect(screen.queryByRole("dialog")).not.toBeInTheDocument();
  });

  it("cancelar no cambia nada", async () => {
    mockSession(true);
    const user = userEvent.setup();
    render(<WithdrawalsPauseCard />);

    await user.click(
      await screen.findByRole("button", { name: "Pausar retiros" }),
    );
    await user.click(screen.getByRole("button", { name: "Cancelar" }));

    expect(screen.queryByRole("dialog")).not.toBeInTheDocument();
    expect(api.updateWithdrawalsPause).not.toHaveBeenCalled();
  });

  it("muestra el error del servidor", async () => {
    mockSession(true);
    vi.mocked(api.getAdminSettings).mockResolvedValue({
      data: { withdrawals_pause: pausedState },
    });
    vi.mocked(api.updateWithdrawalsPause).mockRejectedValue(
      new Error(JSON.stringify({ error: "Los retiros ya están habilitados" })),
    );
    const user = userEvent.setup();
    render(<WithdrawalsPauseCard />);

    await user.click(
      await screen.findByRole("button", { name: "Reanudar retiros" }),
    );
    await user.type(screen.getByLabelText(/Motivo/), "Listo");
    await user.click(
      screen.getByRole("button", { name: "Sí, reanudar retiros" }),
    );

    expect(
      await screen.findByText("Los retiros ya están habilitados"),
    ).toBeInTheDocument();
  });
});
