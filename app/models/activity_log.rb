class ActivityLog < ApplicationRecord
  belongs_to :user
  belongs_to :target, polymorphic: true

  # Acciones permitidas (para validar y ahorrar espacio)
  ACTIONS = %w[
    approve_request
    reject_request
    reset_request_approval
    reverse_withdrawal
    reverse_deposit
    create_request
    update_request
    delete_request
    update_portfolio
    create_investor
    update_investor
    deactivate_investor
    activate_investor
    delete_investor
    create_admin
    update_admin
    delete_admin
    distribute_profit
    apply_referral_commission
    apply_trading_fee
    update_trading_fee
    void_trading_fee
    apply_daily_operating_result
    edit_daily_operating_result
    edit_operation_notes
    create_deposit_option
    update_deposit_option
    delete_deposit_option
    toggle_deposit_option
    update_settings
    send_outgoing_email
    discard_outgoing_email
    schedule_outgoing_email
    unschedule_outgoing_email
    regenerate_outgoing_email
    enable_admin_two_factor
    use_admin_backup_code
    regenerate_admin_backup_codes
    reset_admin_two_factor
    pause_withdrawals
    resume_withdrawals
  ].freeze

  validates :action, presence: true, inclusion: { in: ACTIONS }

  scope :recent, -> { order(created_at: :desc) }
  scope :by_user, ->(user_id) { where(user_id: user_id) }
  scope :by_action, ->(action) { where(action: action) }
  scope :older_than, ->(date) { where('created_at < ?', date) }

  def action_description
    I18N_ACTIONS[action] || action
  end

  I18N_ACTIONS = {
    'approve_request' => 'Solicitud aprobada',
    'reject_request' => 'Solicitud rechazada',
    'reset_request_approval' => 'Aprobación deshecha (solicitud vuelve a pendiente)',
    'reverse_withdrawal' => 'Retiro revertido',
    'reverse_deposit' => 'Depósito revertido',
    'create_request' => 'Solicitud creada',
    'update_request' => 'Solicitud actualizada',
    'delete_request' => 'Solicitud eliminada',
    'update_portfolio' => 'Portfolio actualizado',
    'create_investor' => 'Inversor creado',
    'update_investor' => 'Inversor actualizado',
    'deactivate_investor' => 'Inversor desactivado',
    'activate_investor' => 'Inversor activado',
    'delete_investor' => 'Inversor eliminado',
    'create_admin' => 'Administrador creado',
    'update_admin' => 'Administrador actualizado',
    'delete_admin' => 'Administrador eliminado',
    'distribute_profit' => 'Ganancias distribuidas',
    'apply_referral_commission' => 'Comisión por referido aplicada',
    'apply_trading_fee' => 'Trading fee aplicado',
    'update_trading_fee' => 'Trading fee actualizado',
    'void_trading_fee' => 'Trading fee anulado',
    'apply_daily_operating_result' => 'Operativa diaria aplicada',
    'edit_daily_operating_result' => 'Operativa diaria editada',
    'edit_operation_notes' => 'Observaciones de la operación editadas',
    'create_deposit_option' => 'Opción de depósito creada',
    'update_deposit_option' => 'Opción de depósito actualizada',
    'delete_deposit_option' => 'Opción de depósito eliminada',
    'toggle_deposit_option' => 'Opción de depósito activada/desactivada',
    'update_settings' => 'Configuración actualizada',
    'send_outgoing_email' => 'Correo enviado al inversor',
    'discard_outgoing_email' => 'Correo descartado',
    'schedule_outgoing_email' => 'Correo programado',
    'unschedule_outgoing_email' => 'Programación de correo cancelada',
    'regenerate_outgoing_email' => 'Correo actualizado con el formato vigente',
    'enable_admin_two_factor' => 'Verificación en dos pasos activada',
    'use_admin_backup_code' => 'Ingreso con código de respaldo',
    'regenerate_admin_backup_codes' => 'Códigos de respaldo nuevos',
    'reset_admin_two_factor' => 'Verificación en dos pasos reiniciada',
    'pause_withdrawals' => 'Retiros pausados',
    'resume_withdrawals' => 'Retiros reanudados',
  }.freeze
end
