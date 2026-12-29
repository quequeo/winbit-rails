# frozen_string_literal: true

# Mailer para notificaciones a administradores
class AdminMailer < ApplicationMailer
  OPERATIONS_INBOX = 'contacto@winbit.com.ar'

  # Email cuando se crea una nueva solicitud de depósito.
  # replaced_request: la solicitud pendiente que el inversor corrigió con esta (queda cancelada).
  def new_deposit_notification(request, replaced_request = nil)
    @request = request
    @investor = request.investor
    @amount_label = request_amount_label(request)
    @previous_balance_usdt = format_usdt_amount(@investor.portfolio&.current_balance || 0)
    @review_url = backoffice_url("/requests")
    @method_label = method_label(request)
    @requested_at_label = requested_at_label(request)
    assign_replaced_request(replaced_request)

    mail(
      to: operations_inbox,
      subject: "[Winbit] Nueva solicitud DEPÓSITO#{correction_suffix} · #{@investor.name} · #{@amount_label}"
    )
  end

  # Email cuando se crea una nueva solicitud de retiro
  def new_withdrawal_notification(request, replaced_request = nil)
    @request = request
    @investor = request.investor
    @amount_label = request_amount_label(request)
    @review_url = backoffice_url("/requests")
    @method_label = method_label(request)
    @requested_at_label = requested_at_label(request)
    @is_full = request.amount >= (@investor.portfolio&.current_balance || 0) * 0.99
    assign_withdrawal_balance_preview(@investor, request)
    assign_replaced_request(replaced_request)

    mail(
      to: operations_inbox,
      subject: "[Winbit] Nueva solicitud RETIRO#{correction_suffix} · #{@investor.name} · #{@amount_label}"
    )
  end

  # Email cuando el inversor cancela una solicitud pendiente desde la app.
  def request_cancelled_notification(request)
    @request = request
    @investor = request.investor
    @type_label = request.request_type == 'DEPOSIT' ? 'Depósito' : 'Retiro'
    @amount_label = request_amount_label(request)
    @method_label = method_label(request)
    @requested_at_label = requested_at_label(request)
    @review_url = backoffice_url("/requests")

    mail(
      to: operations_inbox,
      subject: "[Winbit] Solicitud cancelada por el inversor · #{@type_label.upcase} · #{@investor.name} · #{@amount_label}"
    )
  end

  # Email cuando se aprueba un depósito.
  def deposit_approved_notification(request)
    @request = request
    @investor = request.investor
    @amount = format_currency(request.amount)
    @amount_label = request_amount_label(request)
    @method_label = method_label(request)
    @new_balance_usdt = format_usdt_amount(@investor.portfolio&.current_balance || 0)
    @review_url = backoffice_url('/requests')

    mail(
      to: operations_inbox,
      subject: "Depósito aprobado de #{@investor.name} - #{@amount}"
    )
  end

  # Email cuando se aprueba un retiro y se aplica fee por retiro.
  def withdrawal_approved_notification(request, withdrawal_fee = nil)
    @request = request
    @investor = request.investor
    @amount = format_currency(request.amount)
    fee_amount = BigDecimal(withdrawal_fee&.dig(:fee_amount).presence.to_s.presence || '0')
    total_deducted = (BigDecimal(request.amount.to_s) + fee_amount).round(2, :half_up)
    @withdrawal_fee_amount = format_currency(fee_amount)
    @total_deducted = format_currency(total_deducted)
    @show_withdrawal_fee = fee_amount.positive?
    @review_url = backoffice_url('/requests')

    mail(
      to: operations_inbox,
      subject: "Retiro aprobado de #{@investor.name} - #{@amount}"
    )
  end

  TWO_FACTOR_EVENTS = {
    enabled: {
      subject: "Activaste la verificación en dos pasos",
      summary: "Se activó la verificación en dos pasos en tu cuenta de admin. Desde ahora, además de entrar con Google, el panel te pide el código de tu app autenticadora.",
    },
    backup_code_used: {
      subject: "Se usó un código de respaldo",
      summary: "Alguien entró a tu cuenta de admin con uno de tus códigos de respaldo. Cada código sirve una sola vez.",
    },
    backup_codes_regenerated: {
      subject: "Tenés códigos de respaldo nuevos",
      summary: "Se generaron códigos de respaldo nuevos para tu cuenta de admin. Los anteriores ya no sirven.",
    },
    reset: {
      subject: "Se reinició tu verificación en dos pasos",
      summary: "Un Super Admin reinició la verificación en dos pasos de tu cuenta. La próxima vez que entres al panel vas a tener que activarla de nuevo con tu celular.",
    },
  }.freeze

  # Aviso de seguridad al propio admin. Sale siempre, sin pasar por las
  # preferencias de notificación: si no fue él, tiene que enterarse.
  def two_factor_notice(user, event, ip: nil)
    info = TWO_FACTOR_EVENTS.fetch(event.to_sym)
    @summary = info[:summary]
    @ip = ip
    @happened_at_label = Time.current.in_time_zone("America/Argentina/Buenos_Aires").strftime("%d/%m/%Y – %H:%M hs")
    @panel_url = backoffice_url("/")

    mail(to: user.email, subject: "[Winbit] #{info[:subject]}")
  end

  # Aviso a la casilla de operaciones y a los Super Admins cuando se pausan o se
  # reanudan los retiros: si no lo hizo alguien del equipo, se nota enseguida.
  def withdrawals_pause_notice(user, paused:, reason:, ip: nil)
    @paused = paused
    @changed_by = user.email
    @reason = reason
    @ip = ip
    @happened_at_label = Time.current.in_time_zone("America/Argentina/Buenos_Aires").strftime("%d/%m/%Y – %H:%M hs")
    @settings_url = backoffice_url("/settings")

    recipients = (operations_inbox + User.where(role: 'SUPERADMIN').pluck(:email).map(&:downcase)).uniq
    mail(to: recipients, subject: "[Winbit] #{paused ? 'Retiros pausados' : 'Retiros reanudados'}")
  end

  private

  def operations_inbox
    [OPERATIONS_INBOX.downcase]
  end

  def assign_replaced_request(replaced_request)
    @replaced_request = replaced_request
    return unless replaced_request

    @replaced_amount_label = request_amount_label(replaced_request)
    @replaced_requested_at_label = requested_at_label(replaced_request)
  end

  def correction_suffix
    @replaced_request ? ' (corrige una anterior)' : ''
  end
end
