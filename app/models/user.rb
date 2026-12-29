class User < ApplicationRecord
  include UserTwoFactor

  ROLES = %w[ADMIN SUPERADMIN].freeze

  has_many :applied_trading_fees, class_name: 'TradingFee', foreign_key: 'applied_by_id', dependent: :restrict_with_error

  devise :database_authenticatable,
         :recoverable,
         :validatable,
         :omniauthable,
         omniauth_providers: [:google_oauth2]

  validates :role, presence: true, inclusion: { in: ROLES }

  scope :notify_deposits, -> { where(notify_deposit_created: true) }
  scope :notify_withdrawals, -> { where(notify_withdrawal_created: true) }

  def password_required?
    false
  end

  def admin?
    role == 'ADMIN'
  end

  def superadmin?
    role == 'SUPERADMIN'
  end

  def self.from_google_omniauth(auth)
    return nil unless auth.present?

    email =
      if auth.respond_to?(:dig)
        auth.dig('info', 'email').to_s
      elsif auth.respond_to?(:info)
        auth.info&.email.to_s
      else
        ''
      end

    return nil if email.blank?

    provider = auth.respond_to?(:provider) ? auth.provider : (auth['provider'] rescue nil)
    uid = auth.respond_to?(:uid) ? auth.uid : (auth['uid'] rescue nil)

    # Same Google account as an already authorized admin, even if its primary
    # email changed (e.g. moved to a Workspace address); otherwise only emails
    # already whitelisted as admins are allowed.
    user = (find_by(provider: provider, uid: uid) if provider.present? && uid.present?)
    user ||= find_by(email: email)
    return nil unless user

    user.update!(provider: provider, uid: uid) unless user.provider == provider && user.uid == uid
    user
  end
end
