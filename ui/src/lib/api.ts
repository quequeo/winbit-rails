import {
  notifyTwoFactorRequired,
  TWO_FACTOR_REQUIRED_MESSAGE,
} from "./twoFactor";

const DEFAULT_BASE_URL = import.meta.env.PROD ? "" : "http://localhost:3000";

export const API_BASE_URL =
  import.meta.env.VITE_API_BASE_URL || DEFAULT_BASE_URL;
const ADMIN_API_PREFIX = "/api/admin/v1";

// 403 puede ser falta de permisos (Forbidden) o falta del código de la app
// autenticadora (TwoFactorRequired, ver lib/twoFactor.ts).
async function forbiddenError(res: Response): Promise<Error> {
  try {
    const body = await res.json();
    if (body?.code === "two_factor_required") {
      notifyTwoFactorRequired();
      return new Error(TWO_FACTOR_REQUIRED_MESSAGE);
    }
  } catch {
    // sin cuerpo JSON
  }
  return new Error("Forbidden");
}

async function request(path: string, options?: RequestInit) {
  const res = await fetch(`${API_BASE_URL}${path}`, {
    ...options,
    credentials: "include",
    headers: {
      Accept: "application/json",
      "Content-Type": "application/json",
      ...(options?.headers || {}),
    },
  });

  if (!res.ok) {
    // Devise returns 401/403 when not authenticated/authorized.
    if (res.status === 401) throw new Error("Unauthorized");
    if (res.status === 403) throw await forbiddenError(res);

    const contentType = res.headers.get("content-type") || "";
    const body = contentType.includes("application/json")
      ? JSON.stringify(await res.json())
      : await res.text();
    throw new Error(body || `Request failed: ${res.status}`);
  }

  if (res.status === 204) {
    return null;
  }

  const contentType = res.headers.get("content-type") || "";
  if (!contentType.includes("application/json")) {
    const text = await res.text();
    return text ? { data: text } : null;
  }

  // Avoid "Unexpected end of JSON input" on empty bodies.
  const text = await res.text();
  return text ? JSON.parse(text) : null;
}

/** Multipart POST — do not set Content-Type (browser sets boundary). */
async function requestForm(path: string, formData: FormData) {
  const res = await fetch(`${API_BASE_URL}${path}`, {
    method: "POST",
    credentials: "include",
    headers: { Accept: "application/json" },
    body: formData,
  });

  if (!res.ok) {
    if (res.status === 401) throw new Error("Unauthorized");
    if (res.status === 403) throw await forbiddenError(res);

    const contentType = res.headers.get("content-type") || "";
    const body = contentType.includes("application/json")
      ? JSON.stringify(await res.json())
      : await res.text();
    throw new Error(body || `Request failed: ${res.status}`);
  }

  if (res.status === 204) return null;

  const text = await res.text();
  return text ? JSON.parse(text) : null;
}

export const api = {
  adminLogin: (email: string, password: string) =>
    request(`${ADMIN_API_PREFIX}/auth/login`, {
      method: "POST",
      body: JSON.stringify({ email, password }),
    }),
  adminLogout: () =>
    request(`${API_BASE_URL}/users/sign_out`, { method: "DELETE" }),
  getAdminSession: () => request(`${ADMIN_API_PREFIX}/session`),
  getTwoFactorStatus: () => request(`${ADMIN_API_PREFIX}/two_factor`),
  setupTwoFactor: () =>
    request(`${ADMIN_API_PREFIX}/two_factor/setup`, { method: "POST" }),
  enableTwoFactor: (code: string) =>
    request(`${ADMIN_API_PREFIX}/two_factor/enable`, {
      method: "POST",
      body: JSON.stringify({ code }),
    }),
  verifyTwoFactor: (body: { code?: string; backup_code?: string }) =>
    request(`${ADMIN_API_PREFIX}/two_factor/verify`, {
      method: "POST",
      body: JSON.stringify(body),
    }),
  regenerateBackupCodes: (code: string) =>
    request(`${ADMIN_API_PREFIX}/two_factor/backup_codes`, {
      method: "POST",
      body: JSON.stringify({ code }),
    }),
  getAdminDashboard: (params?: { days?: number }) => {
    const qs = new URLSearchParams();
    if (params?.days !== undefined) qs.set("days", params.days.toString());
    const suffix = qs.toString() ? `?${qs.toString()}` : "";
    return request(`${ADMIN_API_PREFIX}/dashboard${suffix}`);
  },
  getAdminInvestors: (params?: {
    sort_by?: string;
    sort_order?: string;
    q?: string;
  }) => {
    const qs = new URLSearchParams();
    if (params?.sort_by) qs.set("sort_by", params.sort_by);
    if (params?.sort_order) qs.set("sort_order", params.sort_order);
    if (params?.q) qs.set("q", params.q);
    const suffix = qs.toString() ? `?${qs.toString()}` : "";
    return request(`${ADMIN_API_PREFIX}/investors${suffix}`);
  },
  getInvestorMonthlyReport: (investorId: string, month?: string) => {
    const qs = new URLSearchParams();
    if (month) qs.set("month", month);
    const suffix = qs.toString() ? `?${qs.toString()}` : "";
    return request(
      `${ADMIN_API_PREFIX}/investors/${investorId}/monthly_report${suffix}`,
    );
  },
  signOut: () => request("/users/sign_out", { method: "DELETE" }),
  getAdminRequests: (params?: {
    status?: string;
    type?: string;
    investor_id?: string;
  }) => {
    const qs = new URLSearchParams();
    if (params?.status) qs.set("status", params.status);
    if (params?.type) qs.set("type", params.type);
    if (params?.investor_id) qs.set("investor_id", params.investor_id);
    const suffix = qs.toString() ? `?${qs.toString()}` : "";
    return request(`${ADMIN_API_PREFIX}/requests${suffix}`);
  },
  createRequest: (body: {
    investor_id: string;
    request_type: string;
    method: string;
    amount: number;
    network?: string;
    wallet_address?: string;
    lemontag?: string;
    status?: string;
    requested_at?: string;
    processed_at?: string;
  }) =>
    request(`${ADMIN_API_PREFIX}/requests`, {
      method: "POST",
      body: JSON.stringify(body),
    }),
  updateRequest: (
    id: string,
    body: {
      investor_id: string;
      request_type: string;
      method: string;
      amount: number;
      network?: string;
      wallet_address?: string;
      lemontag?: string;
      status?: string;
    },
  ) =>
    request(`${ADMIN_API_PREFIX}/requests/${id}`, {
      method: "PATCH",
      body: JSON.stringify(body),
    }),
  deleteRequest: (id: string) =>
    request(`${ADMIN_API_PREFIX}/requests/${id}`, { method: "DELETE" }),
  approveRequest: (id: string, body?: { processed_at?: string }) =>
    request(`${ADMIN_API_PREFIX}/requests/${id}/approve`, {
      method: "POST",
      body: JSON.stringify(body || {}),
    }),
  rejectRequest: (id: string) =>
    request(`${ADMIN_API_PREFIX}/requests/${id}/reject`, { method: "POST" }),
  resetRequestApprovalToPending: (id: string) =>
    request(`${ADMIN_API_PREFIX}/requests/${id}/reset_approval_to_pending`, {
      method: "POST",
    }),
  getOutgoingEmails: (status?: string) =>
    request(
      `${ADMIN_API_PREFIX}/outgoing_emails${status ? `?status=${status}` : ""}`,
    ),
  getOutgoingEmail: (id: string) =>
    request(`${ADMIN_API_PREFIX}/outgoing_emails/${id}`),
  sendOutgoingEmail: (id: string) =>
    request(`${ADMIN_API_PREFIX}/outgoing_emails/${id}/send`, {
      method: "POST",
    }),
  scheduleOutgoingEmail: (id: string, scheduledFor?: string) =>
    request(`${ADMIN_API_PREFIX}/outgoing_emails/${id}/schedule`, {
      method: "POST",
      body: JSON.stringify(scheduledFor ? { scheduled_for: scheduledFor } : {}),
    }),
  unscheduleOutgoingEmail: (id: string) =>
    request(`${ADMIN_API_PREFIX}/outgoing_emails/${id}/unschedule`, {
      method: "POST",
    }),
  regenerateOutgoingEmail: (id: string) =>
    request(`${ADMIN_API_PREFIX}/outgoing_emails/${id}/regenerate`, {
      method: "POST",
    }),
  discardOutgoingEmail: (id: string) =>
    request(`${ADMIN_API_PREFIX}/outgoing_emails/${id}/discard`, {
      method: "POST",
    }),
  downloadRequestReceipt: async (id: string) => {
    const res = await fetch(
      `${API_BASE_URL}${ADMIN_API_PREFIX}/requests/${id}/receipt`,
      {
        credentials: "include",
        headers: { Accept: "application/pdf" },
      },
    );
    if (!res.ok) {
      if (res.status === 401) throw new Error("Unauthorized");
      if (res.status === 403) throw new Error("Forbidden");
      throw new Error(`No se pudo generar el comprobante (${res.status})`);
    }
    const disposition = res.headers.get("Content-Disposition") ?? "";
    const utf8 = disposition.match(/filename*=UTF-8''([^;]+)/i);
    const plain = disposition.match(/filename="?([^";]+)"?/);
    const filename = utf8
      ? decodeURIComponent(utf8[1])
      : plain
        ? plain[1]
        : "Comprobante.pdf";
    const blob = await res.blob();
    const url = URL.createObjectURL(blob);
    const link = document.createElement("a");
    link.href = url;
    link.download = filename;
    link.click();
    URL.revokeObjectURL(url);
  },
  getAdminAdmins: () => request(`${ADMIN_API_PREFIX}/admins`),
  createAdmin: (body: {
    email: string;
    name?: string;
    role: "ADMIN" | "SUPERADMIN";
  }) =>
    request(`${ADMIN_API_PREFIX}/admins`, {
      method: "POST",
      body: JSON.stringify(body),
    }),
  updateAdmin: (
    id: string,
    body: {
      email: string;
      name?: string;
      role: "ADMIN" | "SUPERADMIN";
      notify_deposit_created?: boolean;
      notify_withdrawal_created?: boolean;
    },
  ) =>
    request(`${ADMIN_API_PREFIX}/admins/${id}`, {
      method: "PATCH",
      body: JSON.stringify(body),
    }),
  deleteAdmin: (id: string) =>
    request(`${ADMIN_API_PREFIX}/admins/${id}`, { method: "DELETE" }),
  resetAdminTwoFactor: (id: string) =>
    request(`${ADMIN_API_PREFIX}/admins/${id}/reset_two_factor`, {
      method: "POST",
    }),
  createInvestor: (body: {
    email: string;
    name: string;
    trading_fee_percentage?: number;
    password?: string;
  }) =>
    request(`${ADMIN_API_PREFIX}/investors`, {
      method: "POST",
      body: JSON.stringify(body),
    }),
  updateInvestor: (
    id: string,
    body: {
      email: string;
      name: string;
      status?: "ACTIVE" | "INACTIVE";
      trading_fee_frequency?: "MONTHLY" | "QUARTERLY" | "SEMESTRAL" | "ANNUAL";
      trading_fee_percentage?: number;
      password?: string;
    },
  ) =>
    request(`${ADMIN_API_PREFIX}/investors/${id}`, {
      method: "PATCH",
      body: JSON.stringify(body),
    }),
  deleteInvestor: (id: string) =>
    request(`${ADMIN_API_PREFIX}/investors/${id}`, { method: "DELETE" }),
  toggleInvestorStatus: (id: string) =>
    request(`${ADMIN_API_PREFIX}/investors/${id}/toggle_status`, {
      method: "POST",
    }),
  applyReferralCommission: (
    investorId: string,
    body: { amount: number; applied_at?: string },
  ) =>
    request(
      `${ADMIN_API_PREFIX}/investors/${investorId}/referral_commissions`,
      { method: "POST", body: JSON.stringify(body) },
    ),
  getReferralCommissions: (params?: { page?: number }) => {
    const qs = new URLSearchParams();
    if (params?.page && params.page > 1) qs.set("page", params.page.toString());
    const suffix = qs.toString() ? `?${qs.toString()}` : "";
    return request(`${ADMIN_API_PREFIX}/referral_commissions${suffix}`);
  },
  getAdminSettings: () => request(`${ADMIN_API_PREFIX}/settings`),
  updateAdminSettings: (body: {
    investor_notifications_enabled?: boolean;
    investor_email_whitelist?: string[] | string;
  }) =>
    request(`${ADMIN_API_PREFIX}/settings`, {
      method: "PATCH",
      body: JSON.stringify(body),
    }),
  updateWithdrawalsPause: (body: { paused: boolean; reason: string }) =>
    request(`${ADMIN_API_PREFIX}/settings/withdrawals_pause`, {
      method: "PATCH",
      body: JSON.stringify(body),
    }),
  getActivityLogs: (params?: {
    page?: number;
    per_page?: number;
    user_id?: string;
    filter_action?: string;
  }) => {
    const qs = new URLSearchParams();
    if (params?.page) qs.set("page", params.page.toString());
    if (params?.per_page) qs.set("per_page", params.per_page.toString());
    if (params?.user_id) qs.set("user_id", params.user_id);
    if (params?.filter_action) qs.set("filter_action", params.filter_action);
    const suffix = qs.toString() ? `?${qs.toString()}` : "";
    return request(`${ADMIN_API_PREFIX}/activity_logs${suffix}`);
  },
  // Operativa diaria
  getDailyOperatingResults: (params?: { page?: number; per_page?: number }) => {
    const qs = new URLSearchParams();
    if (params?.page) qs.set("page", params.page.toString());
    if (params?.per_page) qs.set("per_page", params.per_page.toString());
    const suffix = qs.toString() ? `?${qs.toString()}` : "";
    return request(`${ADMIN_API_PREFIX}/daily_operating_results${suffix}`);
  },
  getDailyOperatingMonthlySummary: (params?: {
    months?: number;
    offset?: number;
  }) => {
    const qs = new URLSearchParams();
    if (params?.months) qs.set("months", params.months.toString());
    if (params?.offset !== undefined && params.offset > 0)
      qs.set("offset", params.offset.toString());
    const suffix = qs.toString() ? `?${qs.toString()}` : "";
    return request(
      `${ADMIN_API_PREFIX}/daily_operating_results/monthly_summary${suffix}`,
    );
  },
  getDailyOperatingSeries: (params?: {
    months?: number;
    offset?: number;
    from?: string;
    to?: string;
  }) => {
    const qs = new URLSearchParams();
    if (params?.from) qs.set("from", params.from);
    if (params?.to) qs.set("to", params.to);
    if (params?.months) qs.set("months", params.months.toString());
    if (params?.offset !== undefined && params.offset > 0)
      qs.set("offset", params.offset.toString());
    const suffix = qs.toString() ? `?${qs.toString()}` : "";
    return request(
      `${ADMIN_API_PREFIX}/daily_operating_results/series${suffix}`,
    );
  },
  getDailyOperatingByMonth: (params: { month: string }) => {
    const qs = new URLSearchParams();
    qs.set("month", params.month);
    return request(
      `${ADMIN_API_PREFIX}/daily_operating_results/by_month?${qs.toString()}`,
    );
  },
  previewDailyOperatingResult: (params: {
    date: string;
    percent?: number;
    amount_usd?: number;
    notes?: string;
  }) => {
    const qs = new URLSearchParams();
    qs.set("date", params.date);
    if (params.percent !== undefined)
      qs.set("percent", params.percent.toString());
    if (params.amount_usd !== undefined)
      qs.set("amount_usd", params.amount_usd.toString());
    if (params.notes) qs.set("notes", params.notes);
    return request(
      `${ADMIN_API_PREFIX}/daily_operating_results/preview?${qs.toString()}`,
    );
  },
  createDailyOperatingResult: (body: {
    date: string;
    percent?: number;
    amount_usd?: number;
    notes?: string;
    strategy_operation?: {
      asset?: string;
      timeframe?: string;
      direction?: string;
      result_label?: string;
      ratio?: number;
      opened_at?: string;
      closed_at?: string;
      entry_price?: number;
      exit_price?: number;
      notes?: string;
    };
  }) =>
    request(`${ADMIN_API_PREFIX}/daily_operating_results`, {
      method: "POST",
      body: JSON.stringify(body),
    }),
  editPreviewDailyOperatingResult: (
    id: string,
    params: { percent: number },
  ) => {
    const qs = new URLSearchParams();
    qs.set("percent", params.percent.toString());
    return request(
      `${ADMIN_API_PREFIX}/daily_operating_results/${id}/edit_preview?${qs.toString()}`,
    );
  },
  updateDailyOperatingResult: (
    id: string,
    body: {
      percent: number;
      notes?: string;
      strategy_operation?: {
        asset?: string;
        timeframe?: string;
        direction?: string;
        result_label?: string;
        result_usd?: number;
        ratio?: number;
        opened_at?: string;
        closed_at?: string;
        entry_price?: number;
        exit_price?: number;
        notes?: string;
      };
    },
  ) =>
    request(`${ADMIN_API_PREFIX}/daily_operating_results/${id}`, {
      method: "PATCH",
      body: JSON.stringify(body),
    }),
  // Trading Fees
  getTradingFees: (params?: {
    investor_id?: string;
    include_voided?: boolean;
    page?: number;
    per_page?: number;
  }) => {
    const qs = new URLSearchParams();
    if (params?.investor_id) qs.set("investor_id", params.investor_id);
    if (params?.include_voided !== undefined)
      qs.set("include_voided", String(params.include_voided));
    if (params?.page !== undefined) qs.set("page", String(params.page));
    if (params?.per_page !== undefined)
      qs.set("per_page", String(params.per_page));
    const suffix = qs.toString() ? `?${qs.toString()}` : "";
    return request(`${ADMIN_API_PREFIX}/trading_fees${suffix}`);
  },
  getTradingFeesSummary: (params?: {
    period_start?: string;
    period_end?: string;
    investor_id?: string;
    frequency?: string;
  }) => {
    const qs = new URLSearchParams();
    if (params?.period_start) qs.set("period_start", params.period_start);
    if (params?.period_end) qs.set("period_end", params.period_end);
    if (params?.investor_id) qs.set("investor_id", params.investor_id);
    if (params?.frequency) qs.set("frequency", params.frequency);
    const suffix = qs.toString() ? `?${qs.toString()}` : "";
    return request(
      `${ADMIN_API_PREFIX}/trading_fees/investors_summary${suffix}`,
    );
  },
  calculateTradingFee: (params: {
    investor_id: string;
    fee_percentage: number;
    period_start?: string;
    period_end?: string;
  }) => {
    const qs = new URLSearchParams();
    qs.set("investor_id", params.investor_id);
    qs.set("fee_percentage", params.fee_percentage.toString());
    if (params.period_start) qs.set("period_start", params.period_start);
    if (params.period_end) qs.set("period_end", params.period_end);
    return request(
      `${ADMIN_API_PREFIX}/trading_fees/calculate?${qs.toString()}`,
    );
  },
  applyTradingFee: (body: {
    investor_id: string;
    fee_percentage: number;
    notes?: string;
    period_start?: string;
    period_end?: string;
  }) =>
    request(`${ADMIN_API_PREFIX}/trading_fees`, {
      method: "POST",
      body: JSON.stringify(body),
    }),
  updateTradingFee: (
    id: string,
    body: { fee_percentage: number; notes?: string },
  ) =>
    request(`${ADMIN_API_PREFIX}/trading_fees/${id}`, {
      method: "PATCH",
      body: JSON.stringify(body),
    }),
  deleteTradingFee: (id: string) =>
    request(`${ADMIN_API_PREFIX}/trading_fees/${id}`, { method: "DELETE" }),
  // Deposit Options
  getDepositOptions: () => request(`${ADMIN_API_PREFIX}/deposit_options`),
  createDepositOption: (body: {
    category: string;
    label: string;
    currency: string;
    details: Record<string, unknown>;
    position?: number;
  }) =>
    request(`${ADMIN_API_PREFIX}/deposit_options`, {
      method: "POST",
      body: JSON.stringify(body),
    }),
  updateDepositOption: (
    id: string,
    body: {
      category?: string;
      label?: string;
      currency?: string;
      active?: boolean;
      details?: Record<string, unknown>;
      position?: number;
    },
  ) =>
    request(`${ADMIN_API_PREFIX}/deposit_options/${id}`, {
      method: "PATCH",
      body: JSON.stringify(body),
    }),
  deleteDepositOption: (id: string) =>
    request(`${ADMIN_API_PREFIX}/deposit_options/${id}`, { method: "DELETE" }),
  toggleDepositOption: (id: string) =>
    request(`${ADMIN_API_PREFIX}/deposit_options/${id}/toggle_active`, {
      method: "POST",
    }),
  getStrategyOperations: (params?: {
    from?: string;
    to?: string;
    page?: number;
    per_page?: number;
  }) => {
    const qs = new URLSearchParams();
    if (params?.from) qs.set("from", params.from);
    if (params?.to) qs.set("to", params.to);
    if (params?.page) qs.set("page", params.page.toString());
    if (params?.per_page) qs.set("per_page", params.per_page.toString());
    const suffix = qs.toString() ? `?${qs.toString()}` : "";
    return request(`${ADMIN_API_PREFIX}/strategy_operations${suffix}`);
  },
  // Solo las observaciones: no toca la operativa diaria ni el capital.
  updateStrategyOperationNotes: (id: string, notes: string) =>
    request(`${ADMIN_API_PREFIX}/strategy_operations/${id}/notes`, {
      method: "PATCH",
      body: JSON.stringify({ notes }),
    }),
  getOperationDayCaptureCounts: (params?: { from?: string; to?: string }) => {
    const qs = new URLSearchParams();
    if (params?.from) qs.set("from", params.from);
    if (params?.to) qs.set("to", params.to);
    const suffix = qs.toString() ? `?${qs.toString()}` : "";
    return request(`${ADMIN_API_PREFIX}/operation_day_captures${suffix}`);
  },
  getOperationDayCapturesForDate: (date: string) =>
    request(
      `${ADMIN_API_PREFIX}/operation_day_captures?date=${encodeURIComponent(date)}`,
    ),
  createStrategyOperation: (body: {
    operation_date: string;
    asset: string;
    timeframe?: string;
    direction?: string;
    result_label?: string;
    result_usd?: number;
    ratio?: number;
    opened_at?: string;
    closed_at?: string;
    entry_price?: number;
    exit_price?: number;
    notes?: string;
  }) =>
    request(`${ADMIN_API_PREFIX}/strategy_operations`, {
      method: "POST",
      body: JSON.stringify(body),
    }),
  previewEmailCampaign: (params: {
    month: string;
    subject?: string;
    body?: string;
    sample_investor_id?: string;
  }) => {
    const qs = new URLSearchParams();
    qs.set("month", params.month);
    if (params.subject) qs.set("subject", params.subject);
    if (params.body) qs.set("body", params.body);
    if (params.sample_investor_id) {
      qs.set("sample_investor_id", params.sample_investor_id);
    }
    return request(
      `${ADMIN_API_PREFIX}/email_campaigns/preview?${qs.toString()}`,
    );
  },
  sendEmailCampaignOne: (body: {
    month: string;
    subject: string;
    body: string;
    investor_id: string;
    attachment?: File | null;
    test_email?: string;
    app_button?: boolean;
  }) => {
    if (body.attachment) {
      const form = new FormData();
      form.append("month", body.month);
      form.append("subject", body.subject);
      form.append("body", body.body);
      form.append("investor_id", body.investor_id);
      form.append("attachment", body.attachment);
      if (body.test_email) form.append("test_email", body.test_email);
      form.append("app_button", body.app_button ? "true" : "false");
      return requestForm(`${ADMIN_API_PREFIX}/email_campaigns/send_one`, form);
    }
    return request(`${ADMIN_API_PREFIX}/email_campaigns/send_one`, {
      method: "POST",
      body: JSON.stringify({
        month: body.month,
        subject: body.subject,
        body: body.body,
        investor_id: body.investor_id,
        test_email: body.test_email,
        app_button: body.app_button,
      }),
    });
  },
  sendEmailCampaignMass: (body: {
    month: string;
    subject: string;
    body: string;
    confirm: boolean;
    attachmentsByInvestorId?: Record<string, File>;
    investor_ids?: string[];
    app_button?: boolean;
  }) => {
    const attachments = body.attachmentsByInvestorId || {};
    const hasAttachments = Object.keys(attachments).length > 0;
    if (hasAttachments) {
      const form = new FormData();
      form.append("month", body.month);
      form.append("subject", body.subject);
      form.append("body", body.body);
      form.append("confirm", body.confirm ? "true" : "false");
      form.append("app_button", body.app_button ? "true" : "false");
      if (body.investor_ids) {
        form.append("audience", "selected");
        body.investor_ids.forEach((id) => form.append("investor_ids[]", id));
      }
      Object.entries(attachments).forEach(([investorId, file]) => {
        form.append(`attachments[${investorId}]`, file);
      });
      return requestForm(`${ADMIN_API_PREFIX}/email_campaigns/send_mass`, form);
    }
    return request(`${ADMIN_API_PREFIX}/email_campaigns/send_mass`, {
      method: "POST",
      body: JSON.stringify({
        month: body.month,
        subject: body.subject,
        body: body.body,
        confirm: body.confirm,
        app_button: body.app_button,
        ...(body.investor_ids
          ? { audience: "selected", investor_ids: body.investor_ids }
          : {}),
      }),
    });
  },
  getEmailCampaignSchedules: () =>
    request(`${ADMIN_API_PREFIX}/email_campaigns/schedules`),
  scheduleEmailCampaign: (body: {
    month: string;
    subject: string;
    body: string;
    scheduled_for: string;
    investor_ids?: string[];
    app_button?: boolean;
  }) =>
    request(`${ADMIN_API_PREFIX}/email_campaigns/schedule`, {
      method: "POST",
      body: JSON.stringify({
        month: body.month,
        subject: body.subject,
        body: body.body,
        scheduled_for: body.scheduled_for,
        app_button: body.app_button,
        ...(body.investor_ids
          ? { audience: "selected", investor_ids: body.investor_ids }
          : {}),
      }),
    }),
  cancelEmailCampaignSchedule: (id: string) =>
    request(`${ADMIN_API_PREFIX}/email_campaigns/schedules/${id}/cancel`, {
      method: "POST",
    }),
  getMonthlyReportPdfs: (month: string) => {
    const qs = new URLSearchParams({ month });
    return request(`${ADMIN_API_PREFIX}/monthly_report_pdfs?${qs.toString()}`);
  },
  uploadMonthlyReportPdfs: (params: {
    month: string;
    files: File[];
    investorId?: string;
    preview?: boolean;
    confirm?: boolean;
  }) => {
    const form = new FormData();
    form.append("month", params.month);
    params.files.forEach((file) => form.append("files[]", file));
    if (params.investorId) form.append("investor_id", params.investorId);
    if (params.preview === true) form.append("preview", "true");
    if (params.preview === false) form.append("preview", "false");
    if (params.confirm === true) form.append("confirm", "true");
    if (params.confirm === false) form.append("confirm", "false");
    return requestForm(`${ADMIN_API_PREFIX}/monthly_report_pdfs/bulk`, form);
  },
  generateMonthlyReportPdfs: (params: {
    month: string;
    investorId?: string;
    overwrite?: boolean;
  }) => {
    return request(`${ADMIN_API_PREFIX}/monthly_report_pdfs/generate`, {
      method: "POST",
      body: JSON.stringify({
        month: params.month,
        investor_id: params.investorId,
        overwrite: params.overwrite,
      }),
    });
  },
  previewMonthlyReportPdf: (params: { month: string; investorId: string }) => {
    const qs = new URLSearchParams({
      month: params.month,
      investor_id: params.investorId,
    });
    return request(
      `${ADMIN_API_PREFIX}/monthly_report_pdfs/preview?${qs.toString()}`,
    );
  },
  downloadMonthlyReportPdfsZip: async (month: string) => {
    const res = await fetch(
      `${API_BASE_URL}${ADMIN_API_PREFIX}/monthly_report_pdfs/zip`,
      {
        method: "POST",
        credentials: "include",
        headers: {
          Accept: "application/zip",
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ month }),
      },
    );
    if (!res.ok) {
      if (res.status === 401) throw new Error("Unauthorized");
      if (res.status === 403) throw new Error("Forbidden");
      const contentType = res.headers.get("content-type") || "";
      const body = contentType.includes("application/json")
        ? JSON.stringify(await res.json())
        : await res.text();
      throw new Error(body || `Request failed: ${res.status}`);
    }
    const blob = await res.blob();
    const url = URL.createObjectURL(blob);
    const link = document.createElement("a");
    link.href = url;
    link.download = `Reportes_${month}.zip`;
    link.click();
    URL.revokeObjectURL(url);
  },
  downloadMonthlyReportPdfFile: async (id: string, filename: string) => {
    const res = await fetch(
      `${API_BASE_URL}${ADMIN_API_PREFIX}/monthly_report_pdfs/${id}/file`,
      {
        credentials: "include",
        headers: { Accept: "application/pdf" },
      },
    );
    if (!res.ok) {
      if (res.status === 401) throw new Error("Unauthorized");
      if (res.status === 403) throw new Error("Forbidden");
      throw new Error(`Request failed: ${res.status}`);
    }
    const blob = await res.blob();
    const url = URL.createObjectURL(blob);
    const link = document.createElement("a");
    link.href = url;
    link.download = filename;
    link.click();
    URL.revokeObjectURL(url);
  },
  deleteMonthlyReportPdf: (id: string) =>
    request(`${ADMIN_API_PREFIX}/monthly_report_pdfs/${id}`, {
      method: "DELETE",
    }),
  previewMonthlyReportEmail: (params: {
    month: string;
    subject?: string;
    body?: string;
    investor_id?: string;
  }) => {
    const qs = new URLSearchParams();
    qs.set("month", params.month);
    if (params.subject) qs.set("subject", params.subject);
    if (params.body) qs.set("body", params.body);
    if (params.investor_id) qs.set("investor_id", params.investor_id);
    return request(
      `${ADMIN_API_PREFIX}/monthly_report_emails/preview?${qs.toString()}`,
    );
  },
  sendMonthlyReportEmailOne: (body: {
    month: string;
    subject: string;
    body: string;
    investor_id: string;
    test_email?: string;
  }) =>
    request(`${ADMIN_API_PREFIX}/monthly_report_emails/send_one`, {
      method: "POST",
      body: JSON.stringify(body),
    }),
  sendMonthlyReportEmailMass: (body: {
    month: string;
    subject: string;
    body: string;
    confirm: boolean;
  }) =>
    request(`${ADMIN_API_PREFIX}/monthly_report_emails/send_mass`, {
      method: "POST",
      body: JSON.stringify(body),
    }),
  getMonthlyReportEmailSchedules: (month: string) =>
    request(
      `${ADMIN_API_PREFIX}/monthly_report_emails/schedules?month=${encodeURIComponent(month)}`,
    ),
  scheduleMonthlyReportEmailMass: (body: {
    month: string;
    subject: string;
    body: string;
    scheduled_for: string;
  }) =>
    request(`${ADMIN_API_PREFIX}/monthly_report_emails/schedule`, {
      method: "POST",
      body: JSON.stringify(body),
    }),
  cancelMonthlyReportEmailSchedule: (id: string) =>
    request(
      `${ADMIN_API_PREFIX}/monthly_report_emails/schedules/${id}/cancel`,
      {
        method: "POST",
      },
    ),
};
