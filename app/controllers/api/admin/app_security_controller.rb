# frozen_string_literal: true

module Api
  module Admin
    # Estado de la migración a sesiones con llave de la app del inversor: si
    # quedan pedidos sin llave (app vieja), si el ingreso con Google ya entrega
    # llave y si la puerta vieja está cerrada (PUBLIC_API_REQUIRE_TOKEN).
    class AppSecurityController < BaseController
      def show
        render json: {
          data: {
            tokenRequired: InvestorAuthentication.token_required?,
            googleLoginConfigured: FirebaseIdTokenVerifier.configured?,
            activeSessions: InvestorSession.active.count,
            investorsWithSession: InvestorSession.active.distinct.count(:investor_id),
            legacyCalls: LegacyPublicApiCall.summary(days: 7),
          },
        }
      end
    end
  end
end
