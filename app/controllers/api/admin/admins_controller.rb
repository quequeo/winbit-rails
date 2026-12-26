module Api
  module Admin
    class AdminsController < BaseController
      before_action :require_superadmin!, only: [:create, :update, :destroy, :reset_two_factor]
      before_action :set_admin, only: [:update, :destroy, :reset_two_factor]

      def index
        admins = User.order(created_at: :desc).map { |admin| AdminUserSerializer.new(admin).as_json }
        render json: { data: admins }
      end

      def create
        admin = User.new(admin_create_params)
        admin.save!

        ActivityLogger.log(
          user: current_user,
          action: 'create_admin',
          target: admin
        )

        render json: { data: { id: admin.id } }, status: :created
      rescue ActiveRecord::RecordInvalid => e
        render_error(e.record.errors.full_messages.join(', '), status: :bad_request)
      rescue ActionController::ParameterMissing => e
        render_error(e.message, status: :bad_request)
      end

      def update
        @admin.update!(admin_update_params(@admin))

        ActivityLogger.log(
          user: current_user,
          action: 'update_admin',
          target: @admin
        )

        head :no_content
      rescue ActiveRecord::RecordInvalid => e
        render_error(e.record.errors.full_messages.join(', '), status: :bad_request)
      rescue ActionController::ParameterMissing => e
        render_error(e.message, status: :bad_request)
      end

      def destroy
        if @admin.id == current_user.id
          return render_error('No puedes eliminar tu propia cuenta', status: :forbidden)
        end

        if User.count <= 1
          return render_error('No se puede eliminar el último admin', status: :bad_request)
        end

        ActivityLogger.log(
          user: current_user,
          action: 'delete_admin',
          target: @admin
        )

        @admin.destroy!
        head :no_content
      end

      # Para quien perdió el celular y los códigos de respaldo: la próxima vez que
      # entre, vuelve a activar la verificación con el celular nuevo.
      def reset_two_factor
        if @admin.id == current_user.id
          return render_error('Pedile a otro Super Admin que reinicie tu verificación', status: :forbidden)
        end

        @admin.reset_two_factor!
        ActivityLogger.log(user: current_user, action: 'reset_admin_two_factor', target: @admin)
        notify_two_factor_reset(@admin)
        head :no_content
      end

      private

      def notify_two_factor_reset(admin)
        AdminMailer.two_factor_notice(admin, :reset, ip: request.remote_ip).deliver_now
      rescue StandardError => e
        Rails.logger.error("[admin-2fa] no se pudo enviar el aviso de reinicio: #{e.class}: #{e.message}")
      end

      def set_admin
        @admin = find_record!(model: User, id: params[:id], message: 'Admin no encontrado')
      end

      def admin_create_params
        permitted = params.permit(:email, :name, :role)
        {
          email: permitted.fetch(:email),
          name: permitted[:name],
          role: permitted[:role].presence&.upcase&.in?(User::ROLES) ? permitted[:role].upcase : 'ADMIN',
        }
      end

      def admin_update_params(admin)
        permitted = params.permit(:email, :name, :role, :notify_deposit_created, :notify_withdrawal_created)
        attrs = {
          email: permitted.fetch(:email),
          name: permitted[:name],
          role: permitted[:role].presence&.upcase&.in?(User::ROLES) ? permitted[:role].upcase : admin.role,
        }
        attrs[:notify_deposit_created] = permitted[:notify_deposit_created] if permitted.key?(:notify_deposit_created)
        attrs[:notify_withdrawal_created] = permitted[:notify_withdrawal_created] if permitted.key?(:notify_withdrawal_created)
        attrs
      end
    end
  end
end
