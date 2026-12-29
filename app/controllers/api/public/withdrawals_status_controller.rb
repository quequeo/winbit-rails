# frozen_string_literal: true

module Api
  module Public
    # Para que la app sepa antes de mostrar el formulario si los retiros están
    # pausados. No expone el motivo ni quién lo pausó.
    class WithdrawalsStatusController < BaseController
      def show
        paused = WithdrawalsPause.active?
        render json: {
          data: { paused: paused, message: paused ? WithdrawalsPause::INVESTOR_MESSAGE : nil },
        }
      end
    end
  end
end
