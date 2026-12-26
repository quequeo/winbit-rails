require 'rails_helper'

RSpec.describe UserTwoFactor do
  let(:user) { User.create!(email: 'admin@test.com', role: 'ADMIN') }

  def enroll!
    secret = user.begin_two_factor_setup!
    _result, codes = user.enable_two_factor!(ROTP::TOTP.new(secret).now)
    [secret, codes]
  end

  it 'keeps the secret encrypted and readable only through the app key' do
    secret = user.begin_two_factor_setup!

    expect(user.reload.otp_secret_ciphertext).not_to include(secret)
    expect(user.otp_secret).to eq(secret)
    expect(user.two_factor_enabled?).to be false
  end

  it 'is not enabled until the first code is confirmed' do
    user.begin_two_factor_setup!

    expect(user.enable_two_factor!('123')).to eq([:invalid, nil])
    expect(user.reload.two_factor_enabled?).to be false
  end

  it 'refuses a new setup while enabled' do
    enroll!

    expect { user.begin_two_factor_setup! }.to raise_error(UserTwoFactor::AlreadyEnabled)
  end

  it 'stores backup codes only as digests and spends each one once' do
    _secret, codes = enroll!

    expect(user.backup_codes_remaining).to eq(10)
    expect(user.otp_backup_code_digests).not_to include(codes.first)
    expect(user.authenticate_two_factor(backup_code: " #{codes.first.upcase.delete('-')} ")).to eq(:backup_code)
    expect(user.authenticate_two_factor(backup_code: codes.first)).to eq(:invalid)
    expect(user.reload.backup_codes_remaining).to eq(9)
  end

  it 'does not accept a code again once used' do
    secret, = enroll!

    travel 1.minute do
      code = ROTP::TOTP.new(secret).now
      expect(user.authenticate_two_factor(code: code)).to eq(:otp)
      expect(user.authenticate_two_factor(code: code)).to eq(:invalid)
    end
  end

  it 'locks after 5 failures and forgets the failures after a success' do
    secret, = enroll!

    travel 1.minute do
      3.times { user.authenticate_two_factor(code: '000000') }
      expect(user.reload.otp_failed_attempts).to eq(3)
      expect(user.authenticate_two_factor(code: ROTP::TOTP.new(secret).now)).to eq(:otp)
      expect(user.reload.otp_failed_attempts).to eq(0)

      4.times { user.authenticate_two_factor(code: '000000') }
      expect(user.authenticate_two_factor(code: '000000')).to eq(:locked)
      expect(user.two_factor_locked?).to be true
    end
  end

  it 'changes the generation on reset so old browser verifications stop counting' do
    enroll!
    generation = user.two_factor_generation

    user.reset_two_factor!

    expect(user.two_factor_enabled?).to be false
    expect(user.two_factor_generation).not_to eq(generation)
    expect(user.otp_secret).to be_nil
  end
end
