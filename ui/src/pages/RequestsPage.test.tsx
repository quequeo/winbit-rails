import { describe, it, expect, vi, beforeEach } from "vitest";
import {
  render,
  screen,
  waitFor,
  fireEvent,
  within,
} from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { RequestsPage } from "./RequestsPage";
import { api } from "../lib/api";
import { exportRequestsToExcel } from "../lib/exportRequestsToExcel";

// Mock del módulo api
vi.mock("../lib/api", () => ({
  api: {
    getAdminRequests: vi.fn(),
    getAdminInvestors: vi.fn(),
    getAdminSession: vi.fn(),
    getAdminSettings: vi.fn(),
    createRequest: vi.fn(),
    approveRequest: vi.fn(),
    rejectRequest: vi.fn(),
    resetRequestApprovalToPending: vi.fn(),
  },
}));

vi.mock("../lib/exportRequestsToExcel", () => ({
  exportRequestsToExcel: vi.fn(),
}));

// Mock de window.confirm y window.alert
global.confirm = vi.fn(() => true);
global.alert = vi.fn();

describe("RequestsPage", () => {
  const mockInvestors = [
    { id: "1", email: "inv1@test.com", name: "Investor One" },
    { id: "2", email: "inv2@test.com", name: "Investor Two" },
  ];

  const mockRequests = {
    data: {
      requests: [
        {
          id: "1",
          investor: { id: "1", name: "Investor One" },
          type: "DEPOSIT",
          method: "USDT",
          amount: 1000,
          network: "TRC20",
          status: "PENDING",
          requestedAt: "2024-01-01T10:00:00Z",
        },
        {
          id: "2",
          investor: { id: "2", name: "Investor Two" },
          type: "WITHDRAWAL",
          method: "USDC",
          amount: 500,
          network: null,
          status: "APPROVED",
          requestedAt: "2024-01-02T15:00:00Z",
          processedAt: "2024-01-03T10:00:00Z",
        },
        {
          id: "3",
          investor: { id: "1", name: "Investor One" },
          type: "DEPOSIT",
          method: "USDT",
          amount: 500,
          network: "TRC20",
          status: "REVERSED",
          requestedAt: "2024-01-03T10:00:00Z",
          processedAt: "2024-01-04T10:00:00Z",
          attachmentUrl:
            "https://firebasestorage.googleapis.com/v1/b/bucket/o/file.pdf",
        },
        {
          id: "4",
          investor: { id: "2", name: "Investor Two" },
          type: "WITHDRAWAL",
          method: "BANK_USD",
          amount: 200,
          network: null,
          status: "REJECTED",
          requestedAt: "2024-01-05T10:00:00Z",
        },
      ],
      pendingCount: 1,
    },
  };

  beforeEach(() => {
    vi.clearAllMocks();
    vi.mocked(api.getAdminInvestors).mockResolvedValue({ data: mockInvestors });
    vi.mocked(api.getAdminSettings).mockResolvedValue({
      data: { withdrawals_pause: { paused: false } },
    });
    vi.mocked(api.getAdminSession).mockResolvedValue({
      data: { email: "admin@test.com", superadmin: false },
    });
  });

  describe("Listar solicitudes", () => {
    it("renders loading state initially", async () => {
      vi.mocked(api.getAdminRequests).mockImplementation(
        () => new Promise(() => {}),
      );

      render(<RequestsPage />);

      await waitFor(() => {
        expect(screen.getByText("Cargando...")).toBeInTheDocument();
      });
    });

    it("renders requests list after loading", async () => {
      vi.mocked(api.getAdminRequests).mockResolvedValue(mockRequests);

      render(<RequestsPage />);

      // Wait for data to be rendered
      await waitFor(() => {
        expect(screen.getAllByText("Investor One").length).toBeGreaterThan(0);
      });

      expect(screen.getAllByText("Investor Two").length).toBeGreaterThan(0);
      expect(api.getAdminRequests).toHaveBeenCalled();
    });

    it("renders error message when fetch fails", async () => {
      vi.mocked(api.getAdminRequests).mockRejectedValue(
        new Error("Network error"),
      );

      render(<RequestsPage />);

      await waitFor(() => {
        expect(screen.getByText("Network error")).toBeInTheDocument();
      });
    });

    it("shows pending count", async () => {
      vi.mocked(api.getAdminRequests).mockResolvedValue(mockRequests);

      render(<RequestsPage />);

      await waitFor(() => {
        expect(screen.getByText(/1 solicitud pendiente/i)).toBeInTheDocument();
      });
    });
  });

  describe("Filtros", () => {
    it("filters by status", async () => {
      vi.mocked(api.getAdminRequests).mockResolvedValue(mockRequests);

      render(<RequestsPage />);

      await waitFor(() => {
        expect(api.getAdminRequests).toHaveBeenCalledWith({
          status: "PENDING",
          type: undefined,
          investor_id: undefined,
        });
      });

      const statusSelect = screen.getByLabelText("Estado");
      fireEvent.change(statusSelect, { target: { value: "" } });

      await waitFor(() => {
        expect(api.getAdminRequests).toHaveBeenCalledWith({
          status: undefined,
          type: undefined,
          investor_id: undefined,
        });
      });

      fireEvent.change(statusSelect, { target: { value: "APPROVED" } });

      await waitFor(() => {
        expect(api.getAdminRequests).toHaveBeenCalledWith({
          status: "APPROVED",
          type: undefined,
          investor_id: undefined,
        });
      });
    });

    it("filters by type", async () => {
      vi.mocked(api.getAdminRequests).mockResolvedValue(mockRequests);

      render(<RequestsPage />);

      await waitFor(() => {
        expect(api.getAdminRequests).toHaveBeenCalled();
      });

      const typeSelect = screen.getByLabelText("Tipo");
      fireEvent.change(typeSelect, { target: { value: "DEPOSIT" } });

      await waitFor(() => {
        expect(api.getAdminRequests).toHaveBeenCalledWith({
          status: "PENDING",
          type: "DEPOSIT",
          investor_id: undefined,
        });
      });
    });

    it("filters by investor", async () => {
      vi.mocked(api.getAdminRequests).mockResolvedValue(mockRequests);
      vi.mocked(api.getAdminInvestors).mockResolvedValue({
        data: [
          { id: "inv-1", email: "inv1@test.com", name: "Investor One" },
          { id: "inv-2", email: "inv2@test.com", name: "Investor Two" },
        ],
      });

      render(<RequestsPage />);

      await waitFor(() => {
        expect(screen.getByRole("option", { name: "Investor One" })).toBeInTheDocument();
      });

      fireEvent.change(screen.getByLabelText("Buscar por inversor"), {
        target: { value: "inv-1" },
      });

      await waitFor(() => {
        expect(api.getAdminRequests).toHaveBeenCalledWith({
          status: "PENDING",
          type: undefined,
          investor_id: "inv-1",
        });
      });
    });
  });

  describe("Exportar a Excel", () => {
    it("shows export button and calls export with filtered requests when clicked", async () => {
      vi.mocked(api.getAdminRequests).mockResolvedValue(mockRequests);

      render(<RequestsPage />);

      await waitFor(() => {
        expect(api.getAdminRequests).toHaveBeenCalled();
      });

      const exportBtn = screen.getByRole("button", {
        name: /Exportar a Excel/i,
      });
      expect(exportBtn).toBeInTheDocument();
      expect(exportBtn).not.toBeDisabled();

      fireEvent.click(exportBtn);

      expect(vi.mocked(exportRequestsToExcel)).toHaveBeenCalledWith(
        mockRequests.data.requests,
      );
    });

    it("disables export button when there are no requests", async () => {
      vi.mocked(api.getAdminRequests).mockResolvedValue({
        data: { requests: [], pendingCount: 0 },
      });

      render(<RequestsPage />);

      await waitFor(() => {
        expect(api.getAdminRequests).toHaveBeenCalled();
      });

      const exportBtn = await screen.findByRole("button", {
        name: /Exportar a Excel/i,
      });
      expect(exportBtn).toBeDisabled();
    });
  });

  describe("Crear solicitud", () => {
    it('shows form when "+ Agregar Solicitud" button is clicked', async () => {
      vi.mocked(api.getAdminRequests).mockResolvedValue(mockRequests);

      render(<RequestsPage />);

      await waitFor(() => {
        expect(api.getAdminRequests).toHaveBeenCalled();
      });

      const addButton = await screen.findByRole("button", {
        name: /Agregar Solicitud/i,
      });
      fireEvent.click(addButton);

      expect(screen.getByText("Nueva Solicitud")).toBeInTheDocument();
    });

    it("creates new request successfully", async () => {
      vi.mocked(api.getAdminRequests).mockResolvedValue(mockRequests);
      vi.mocked(api.createRequest).mockResolvedValue({ data: { id: "3" } });

      const user = userEvent.setup({ delay: null });
      render(<RequestsPage />);

      await waitFor(() => {
        expect(api.getAdminRequests).toHaveBeenCalled();
      });

      // Open form
      const addButton = await screen.findByRole("button", {
        name: /Agregar Solicitud/i,
      });
      await user.click(addButton);

      // Fill form
      const investorSelect = screen.getByLabelText(/Inversor \*/);
      await user.selectOptions(investorSelect, "1");

      const typeSelect = screen.getByLabelText(/Tipo \*/i);
      await user.selectOptions(typeSelect, "DEPOSIT");

      const amountInput = screen.getByPlaceholderText("1000");
      await user.type(amountInput, "2000");

      // Submit
      const submitButton = screen.getByRole("button", {
        name: /Crear Solicitud/i,
      });
      await user.click(submitButton);

      await waitFor(() => {
        expect(api.createRequest).toHaveBeenCalledWith(
          expect.objectContaining({
            investor_id: "1",
            request_type: "DEPOSIT",
            method: "USDT",
            amount: 2000,
            status: "PENDING",
          }),
        );
      });
    });

    it("shows alert on create error", async () => {
      vi.mocked(api.getAdminRequests).mockResolvedValue(mockRequests);
      vi.mocked(api.createRequest).mockRejectedValue(
        new Error("Create failed"),
      );

      const alertSpy = vi.spyOn(window, "alert").mockImplementation(() => {});
      const user = userEvent.setup();

      render(<RequestsPage />);

      await waitFor(() => expect(api.getAdminRequests).toHaveBeenCalled());

      const addButton = await screen.findByRole("button", {
        name: /Agregar Solicitud/i,
      });
      await user.click(addButton);

      const investorSelect = screen.getByLabelText(/Inversor \*/);
      await user.selectOptions(investorSelect, "1");

      const amountInput = screen.getByPlaceholderText("1000");
      await user.type(amountInput, "1000");

      const submitButton = screen.getByRole("button", {
        name: /Crear Solicitud/i,
      });
      await user.click(submitButton);

      await waitFor(() =>
        expect(alertSpy).toHaveBeenCalledWith("Create failed"),
      );

      alertSpy.mockRestore();
    });

    it("shows generic alert when create rejects with non-Error", async () => {
      vi.mocked(api.getAdminRequests).mockResolvedValue(mockRequests);
      vi.mocked(api.createRequest).mockRejectedValue("string error");

      const alertSpy = vi.spyOn(window, "alert").mockImplementation(() => {});
      const user = userEvent.setup();

      render(<RequestsPage />);

      await waitFor(() => expect(api.getAdminRequests).toHaveBeenCalled());

      await user.click(
        screen.getByRole("button", { name: /Agregar Solicitud/i }),
      );
      await user.selectOptions(screen.getByLabelText(/Inversor \*/), "1");
      await user.type(screen.getByPlaceholderText("1000"), "1000");
      await user.click(
        screen.getByRole("button", { name: /Crear Solicitud/i }),
      );

      await waitFor(() =>
        expect(alertSpy).toHaveBeenCalledWith("Error al guardar solicitud"),
      );

      alertSpy.mockRestore();
    });
  });

  describe("Aprobar/Rechazar solicitud", () => {
    it("approves pending request", async () => {
      vi.mocked(api.getAdminRequests).mockResolvedValue(mockRequests);
      vi.mocked(api.approveRequest).mockResolvedValue({});

      const user = userEvent.setup();
      render(<RequestsPage />);

      await waitFor(() => {
        expect(api.getAdminRequests).toHaveBeenCalled();
      });

      const approveButtons = screen.getAllByRole("button", {
        name: /Aprobar/i,
      });
      await user.click(approveButtons[0]);

      await waitFor(() => {
        expect(api.approveRequest).toHaveBeenCalledWith("1");
      });
    });

    it("rejects pending request", async () => {
      vi.mocked(api.getAdminRequests).mockResolvedValue(mockRequests);
      vi.mocked(api.rejectRequest).mockResolvedValue({});

      const user = userEvent.setup();
      render(<RequestsPage />);

      await waitFor(() => {
        expect(api.getAdminRequests).toHaveBeenCalled();
      });

      const rejectButtons = screen.getAllByRole("button", {
        name: /Rechazar/i,
      });
      await user.click(rejectButtons[0]);

      await waitFor(() => {
        expect(api.rejectRequest).toHaveBeenCalledWith("1");
      });
    });
  });

  describe("Retiros pausados", () => {
    const pendingBoth = {
      data: {
        requests: [
          {
            id: "10",
            investor: { id: "1", name: "Investor One" },
            type: "DEPOSIT",
            method: "USDT",
            amount: 100,
            network: "TRC20",
            status: "PENDING",
            requestedAt: "2024-01-01T10:00:00Z",
          },
          {
            id: "11",
            investor: { id: "2", name: "Investor Two" },
            type: "WITHDRAWAL",
            method: "USDT",
            amount: 50,
            network: "TRC20",
            status: "PENDING",
            requestedAt: "2024-01-02T10:00:00Z",
          },
        ],
        pendingCount: 2,
      },
    };

    it("muestra el aviso y no deja aprobar retiros, pero sí depósitos", async () => {
      vi.mocked(api.getAdminSettings).mockResolvedValue({
        data: { withdrawals_pause: { paused: true } },
      });
      vi.mocked(api.getAdminRequests).mockResolvedValue(pendingBoth);

      render(<RequestsPage />);

      expect(await screen.findByText(/Retiros pausados\./)).toBeInTheDocument();
      const approveButtons = await screen.findAllByRole("button", {
        name: /Aprobar/i,
      });
      const withdrawalButtons = approveButtons.filter(
        (b) => b.getAttribute("title") === "Retiros pausados",
      );
      expect(withdrawalButtons.length).toBeGreaterThan(0);
      withdrawalButtons.forEach((b) => expect(b).toBeDisabled());
      approveButtons
        .filter((b) => b.getAttribute("title") !== "Retiros pausados")
        .forEach((b) => expect(b).not.toBeDisabled());
    });

    it("muestra el mensaje del servidor si el retiro no se puede aprobar", async () => {
      vi.mocked(api.getAdminRequests).mockResolvedValue(pendingBoth);
      vi.mocked(api.approveRequest).mockRejectedValue(
        new Error(
          JSON.stringify({
            error: "Los retiros están pausados.",
            code: "withdrawals_paused",
          }),
        ),
      );

      const user = userEvent.setup();
      render(<RequestsPage />);

      const approveButtons = await screen.findAllByRole("button", {
        name: /Aprobar/i,
      });
      await user.click(approveButtons[approveButtons.length - 1]);

      expect(
        await screen.findByText("Los retiros están pausados."),
      ).toBeInTheDocument();
    });
  });

  describe("Errores approve/reject", () => {
    it("shows error when approve fails", async () => {
      vi.mocked(api.getAdminRequests).mockResolvedValue(mockRequests);
      vi.mocked(api.approveRequest).mockRejectedValue(
        new Error("Approve failed"),
      );

      const user = userEvent.setup();
      render(<RequestsPage />);

      await waitFor(() => expect(api.getAdminRequests).toHaveBeenCalled());

      const approveButtons = screen.getAllByRole("button", {
        name: /Aprobar/i,
      });
      await user.click(approveButtons[0]);

      await waitFor(() =>
        expect(screen.getByText("Approve failed")).toBeInTheDocument(),
      );
    });

    it("shows error when reject fails", async () => {
      vi.mocked(api.getAdminRequests).mockResolvedValue(mockRequests);
      vi.mocked(api.rejectRequest).mockRejectedValue(
        new Error("Reject failed"),
      );

      const user = userEvent.setup();
      render(<RequestsPage />);

      await waitFor(() => expect(api.getAdminRequests).toHaveBeenCalled());

      const rejectButtons = screen.getAllByRole("button", {
        name: /Rechazar/i,
      });
      await user.click(rejectButtons[0]);

      await waitFor(() =>
        expect(screen.getByText("Reject failed")).toBeInTheDocument(),
      );
    });
  });

  describe("Form cancel", () => {
    it("closes and resets form when Cancelar is clicked", async () => {
      vi.mocked(api.getAdminRequests).mockResolvedValue(mockRequests);

      const user = userEvent.setup();
      render(<RequestsPage />);

      await waitFor(() => expect(api.getAdminRequests).toHaveBeenCalled());

      await user.click(
        screen.getByRole("button", { name: /Agregar Solicitud/i }),
      );
      expect(screen.getByText("Nueva Solicitud")).toBeInTheDocument();

      const form = screen
        .getByRole("button", { name: /Crear Solicitud/i })
        .closest("form")!;
      const cancelInForm = within(form).getByRole("button", {
        name: "Cancelar",
      });
      await user.click(cancelInForm);

      await waitFor(() =>
        expect(screen.queryByText("Nueva Solicitud")).not.toBeInTheDocument(),
      );
    });
  });

  describe("AttachmentViewer", () => {
    it("renders attachment link for deposit with PDF", async () => {
      vi.mocked(api.getAdminRequests).mockResolvedValue(mockRequests);

      render(<RequestsPage />);

      await waitFor(() =>
        expect(screen.getAllByTitle("Ver PDF").length).toBeGreaterThan(0),
      );

      const pdfLinks = screen.getAllByTitle("Ver PDF");
      expect(pdfLinks.length).toBeGreaterThan(0);
    });

    it("opens data URL as blob in new tab on click", async () => {
      const requestsWithDataUrl = {
        data: {
          requests: [
            {
              id: "1",
              investor: { id: "1", name: "Investor One" },
              type: "DEPOSIT",
              method: "USDT",
              amount: 1000,
              network: "TRC20",
              status: "PENDING",
              requestedAt: "2024-01-01T10:00:00Z",
              attachmentUrl: "data:application/pdf;base64,JVBGRi0xLjM=",
            },
          ],
          pendingCount: 1,
        },
      };
      vi.mocked(api.getAdminRequests).mockResolvedValue(requestsWithDataUrl);

      const openSpy = vi.spyOn(window, "open").mockImplementation(() => null);
      const createObjectURLStub = vi.fn(() => "blob:mock-url");
      const revokeObjectURLStub = vi.fn();
      vi.stubGlobal("URL", {
        ...URL,
        createObjectURL: createObjectURLStub,
        revokeObjectURL: revokeObjectURLStub,
      });

      const user = userEvent.setup();
      render(<RequestsPage />);

      await waitFor(() =>
        expect(
          screen.getAllByTitle(/Ver (PDF|comprobante)/).length,
        ).toBeGreaterThan(0),
      );

      const links = screen.getAllByTitle(/Ver (PDF|comprobante)/);
      await user.click(links[0]);

      expect(openSpy).toHaveBeenCalledWith("blob:mock-url", "_blank");
      openSpy.mockRestore();
      vi.unstubAllGlobals();
    });
  });

  describe("Deshacer aprobación (superadmin)", () => {
    it("muestra el botón y llama al endpoint al confirmar", async () => {
      vi.mocked(api.getAdminSession).mockResolvedValue({
        data: { email: "sa@test.com", superadmin: true },
      });
      const oneApproved = {
        data: {
          requests: [
            {
              id: "wd-1",
              investor: { id: "2", name: "Investor Two" },
              type: "WITHDRAWAL",
              method: "USDC",
              amount: 500,
              network: null,
              status: "APPROVED",
              requestedAt: "2024-01-02T15:00:00Z",
              processedAt: "2024-01-03T10:00:00Z",
            },
          ],
          pendingCount: 0,
        },
      };
      vi.mocked(api.getAdminRequests).mockResolvedValue(oneApproved);
      vi.mocked(api.resetRequestApprovalToPending).mockResolvedValue(null);

      const user = userEvent.setup();
      render(<RequestsPage />);

      const buttons = await screen.findAllByRole("button", {
        name: /Deshacer aprobación/i,
      });
      expect(buttons.length).toBeGreaterThan(0);
      await user.click(buttons[0]);

      expect(api.resetRequestApprovalToPending).toHaveBeenCalledWith("wd-1");
    });
  });

  describe("Cancelada por el inversor", () => {
    const oneCancelled = {
      data: {
        requests: [
          {
            id: "cx-1",
            investor: { id: "1", name: "Investor One" },
            type: "DEPOSIT",
            method: "USDT",
            amount: 300,
            network: "TRC20",
            status: "CANCELLED",
            requestedAt: "2024-01-06T10:00:00Z",
          },
        ],
        pendingCount: 0,
      },
    };

    it("muestra la etiqueta y no ofrece aprobar ni rechazar", async () => {
      vi.mocked(api.getAdminRequests).mockResolvedValue(oneCancelled);

      render(<RequestsPage />);

      const labels = await screen.findAllByText("Cancelada por el inversor");
      expect(labels.length).toBeGreaterThan(0);
      expect(
        screen.queryByRole("button", { name: "Aprobar" }),
      ).not.toBeInTheDocument();
      expect(
        screen.queryByRole("button", { name: "Rechazar" }),
      ).not.toBeInTheDocument();
    });

    it("permite filtrar por cancelados", async () => {
      vi.mocked(api.getAdminRequests).mockResolvedValue(oneCancelled);

      render(<RequestsPage />);

      const statusSelect = await screen.findByLabelText("Estado");
      fireEvent.change(statusSelect, { target: { value: "CANCELLED" } });

      await waitFor(() => {
        expect(api.getAdminRequests).toHaveBeenCalledWith({
          status: "CANCELLED",
          type: undefined,
          investor_id: undefined,
        });
      });
    });
  });
});
