# frozen_string_literal: true

# Un intento de ingreso (login) o de cambio de clave de un inversor.
# Nunca guarda la clave: solo con cuál se entró (propia o compartida).
class InvestorLoginEvent < ApplicationRecord
  ACTIONS = %w[login change_password password_reset_request password_reset].freeze
  AUTH_METHODS = %w[own_password shared_password google].freeze

  belongs_to :investor, optional: true

  validates :email, presence: true
  validates :action, inclusion: { in: ACTIONS }
  validates :auth_method, inclusion: { in: AUTH_METHODS }, allow_nil: true

  scope :failed, -> { where(success: false) }

  def self.recent_failures_for(email, within:)
    failed.where(email: email, created_at: within.ago..).where.not(action: 'password_reset_request').count
  end

  def self.recent_reset_requests_for(email, within:)
    where(action: 'password_reset_request', email: email, created_at: within.ago..).count
  end
end
