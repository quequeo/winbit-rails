# frozen_string_literal: true

# Identifica al inversor de la API pública por su llave de sesión
# (Authorization: Bearer <token>), no por el mail.
#
# Modo convivencia: mientras PUBLIC_API_REQUIRE_TOKEN no esté en "true", un
# pedido sin llave sigue funcionando como antes (por mail), pero queda anotado
# en legacy_public_api_calls. Con la variable en "true", sin llave → 401.
# Una llave vencida o cerrada siempre da 401, y una llave de un inversor con un
# mail de otro, 403.
module InvestorAuthentication
  extend ActiveSupport::Concern

  SESSION_EXPIRED_MESSAGE = 'Tu sesión venció. Ingresá de nuevo.'
  INACTIVE_MESSAGE = 'Investor is not active'
  EMAIL_MISMATCH_MESSAGE = 'No tenés acceso a los datos de otra cuenta'

  included do
    before_action :authenticate_investor!
  end

  class_methods do
    def skip_investor_authentication(**options)
      skip_before_action :authenticate_investor!, **options
    end
  end

  def self.token_required?
    ActiveModel::Type::Boolean.new.cast(ENV['PUBLIC_API_REQUIRE_TOKEN'].to_s.strip.presence) == true
  end

  private

  attr_reader :current_investor, :current_investor_session

  def authenticate_investor!
    token = bearer_token
    return authenticate_with_token!(token) if token
    return render_session_required if InvestorAuthentication.token_required?

    record_legacy_call
  end

  def authenticate_with_token!(token)
    session = InvestorSession.find_by_token(token)
    return render_session_required unless session

    investor = session.investor
    return render_error(INACTIVE_MESSAGE, status: :forbidden) unless investor.status_active?

    session.touch_usage!(ip: request.remote_ip)
    @current_investor_session = session
    @current_investor = investor
  end

  def bearer_token
    header = request.authorization.to_s
    return nil unless header.start_with?('Bearer ')

    header.delete_prefix('Bearer ').strip.presence
  end

  def render_session_required
    render json: { error: SESSION_EXPIRED_MESSAGE, code: 'session_required' }, status: :unauthorized
  end

  # El inversor del pedido: con llave, el de la llave (y si el pedido trae un
  # mail tiene que ser el mismo); sin llave (modo convivencia), el del mail.
  # Si no corresponde, ya respondió el error y devuelve nil.
  def resolve_investor(email:, includes: nil)
    return investor_from_session(email, includes) if current_investor

    if email.blank?
      render_session_required
      return nil
    end

    investor = find_investor_by_email(email: email.to_s.strip.downcase, includes: includes, message: 'Investor not found')
    return nil unless investor
    return nil unless require_active_investor!(investor, message: INACTIVE_MESSAGE)

    investor
  end

  # El mail de la dirección (investor/*email). En las rutas investor/me no hay.
  def email_from_path
    params[:email].present? ? CGI.unescape(params[:email].to_s) : nil
  end

  def investor_from_session(email, includes)
    if email.present? && email.to_s.strip.downcase != current_investor.email
      render_error(EMAIL_MISMATCH_MESSAGE, status: :forbidden)
      return nil
    end

    return current_investor if includes.blank?

    Investor.includes(*Array(includes)).find(current_investor.id)
  end

  def record_legacy_call
    LegacyPublicApiCall.record!(
      endpoint: "#{controller_name}##{action_name}",
      email: legacy_email_hint,
      ip: request.remote_ip,
      user_agent: request.user_agent
    )
    Rails.logger.info("[legacy_public_call] #{controller_name}##{action_name} ip=#{request.remote_ip}")
  rescue ActiveRecord::ActiveRecordError => e
    # Que un problema al anotar no corte el pedido.
    Rails.logger.error("[legacy_public_call] no se pudo registrar: #{e.class}: #{e.message}")
  end

  # El mail que trae el pedido viejo (en la dirección o en el cuerpo), solo para el registro.
  def legacy_email_hint
    raw = params[:email].presence ||
          params.dig(:request, :email).presence ||
          params.dig(:subscription, :email).presence
    CGI.unescape(raw.to_s)
  end
end
