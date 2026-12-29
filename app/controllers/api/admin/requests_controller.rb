module Api
  module Admin
    class RequestsController < BaseController
      before_action :set_request, only: [:update, :destroy, :approve, :reject, :reset_approval_to_pending]
      before_action :require_superadmin!, only: [:reset_approval_to_pending]

      def create
        permitted = params.permit(
          :investor_id, :request_type, :method, :amount, :network, :wallet_address, :lemontag,
          :status, :requested_at, :processed_at, :asset
        )

        investor = find_investor_by_id(id: permitted.fetch(:investor_id))
        return unless investor

        requested_at = permitted[:requested_at].presence || permitted[:processed_at].presence
        processed_at = permitted[:processed_at].presence
        status_param = (permitted[:status] || 'PENDING').to_s

        if permitted[:request_type].to_s == 'WITHDRAWAL' && status_param == 'APPROVED' && WithdrawalsPause.active?
          return render_withdrawals_paused
        end

        req = InvestorRequest.new(
          investor_id: investor.id,
          request_type: permitted.fetch(:request_type),
          method: permitted.fetch(:method),
          amount: permitted.fetch(:amount),
          network: permitted[:network].presence,
          asset: permitted[:asset].presence,
          wallet_address: permitted[:wallet_address].presence,
          lemontag: permitted[:lemontag].presence,
          status: 'PENDING',
          requested_at: requested_at || Time.current,
        )

        req.save!

        if status_param == 'PENDING'
          ActivityLogger.log(
            user: current_user,
            action: 'create_request',
            target: req,
            metadata: { request_type: req.request_type, amount: req.amount.to_f, method: req.method }
          )
        elsif status_param == 'APPROVED'
          Requests::Approve.new(request_id: req.id, processed_at: processed_at, approved_by: current_user).call
          ActivityLogger.log(
            user: current_user,
            action: 'approve_request',
            target: req.reload,
            metadata: { request_type: req.request_type, amount: req.amount.to_f, method: req.method }
          )
        elsif status_param == 'REJECTED'
          req.update!(status: 'REJECTED', processed_at: (processed_at.presence || Time.current))
          ActivityLogger.log(
            user: current_user,
            action: 'reject_request',
            target: req,
            metadata: { request_type: req.request_type, amount: req.amount.to_f }
          )
        end

        render json: { data: { id: req.id } }, status: :created
      end

      def update
        if @request.status == 'CANCELLED'
          return render_error('No se puede editar una solicitud cancelada por el inversor', status: :unprocessable_content)
        end

        permitted = params.permit(
          :investor_id, :request_type, :method, :amount, :network, :wallet_address, :lemontag, :status, :asset
        )

        investor = find_investor_by_id(id: permitted.fetch(:investor_id))
        return unless investor
        if permitted.key?(:status) && permitted[:status].to_s != @request.status
          return render_error(
            'No se puede cambiar status desde update. Usar approve/reject.',
            status: :unprocessable_content
          )
        end

        @request.update!(
          investor_id: investor.id,
          request_type: permitted.fetch(:request_type),
          method: permitted.fetch(:method),
          amount: permitted.fetch(:amount),
          network: permitted[:network].presence,
          asset: permitted.key?(:asset) ? permitted[:asset].presence : @request.asset,
          wallet_address: permitted[:wallet_address].presence,
          lemontag: permitted[:lemontag].presence,
          status: @request.status,
        )

        ActivityLogger.log(
          user: current_user,
          action: 'update_request',
          target: @request,
          metadata: {
            request_type: @request.request_type,
            amount: @request.amount.to_f,
            method: @request.method,
          }
        )

        head :no_content
      end

      def destroy
        if @request.status == 'APPROVED'
          return render_error('No se puede eliminar solicitudes aprobadas', status: :unprocessable_content)
        end

        ActivityLogger.log(
          user: current_user,
          action: 'delete_request',
          target: @request,
          metadata: {
            request_type: @request.request_type,
            amount: @request.amount.to_f,
            status: @request.status
          }
        )
        @request.destroy!
        head :no_content
      rescue StandardError => e
        render_error(e.message, status: :bad_request)
      end

      def approve
        Requests::Approve.new(request_id: @request.id, processed_at: params[:processed_at], approved_by: current_user).call

        ActivityLogger.log(
          user: current_user,
          action: 'approve_request',
          target: @request,
          metadata: {
            request_type: @request.request_type,
            amount: @request.amount.to_f,
            method: @request.method
          }
        )

        head :no_content
      rescue WithdrawalsPause::Active
        render_withdrawals_paused
      rescue StandardError => e
        render_error(e.message, status: :bad_request)
      end

      def reject
        Requests::Reject.new(request_id: @request.id).call

        ActivityLogger.log(
          user: current_user,
          action: 'reject_request',
          target: @request,
          metadata: {
            request_type: @request.request_type,
            amount: @request.amount.to_f
          }
        )

        head :no_content
      rescue StandardError => e
        render_error(e.message, status: :bad_request)
      end

      def reset_approval_to_pending
        Requests::ResetApprovedRequestToPending.new(request_id: @request.id).call

        ActivityLogger.log(
          user: current_user,
          action: 'reset_request_approval',
          target: @request.reload,
          metadata: {
            request_type: @request.request_type,
            amount: @request.amount.to_f,
            method: @request.method,
          }
        )

        head :no_content
      rescue StandardError => e
        render_error(e.message, status: :bad_request)
      end

      private

      def render_withdrawals_paused
        render json: { error: WithdrawalsPause::ADMIN_MESSAGE, code: WithdrawalsPause::ERROR_CODE }, status: :locked
      end

      def set_request
        @request = find_record!(
          model: InvestorRequest,
          id: params[:id],
          message: 'Solicitud no encontrada'
        )
      end
    end
  end
end
