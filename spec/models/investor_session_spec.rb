require 'rails_helper'

RSpec.describe InvestorSession, type: :model do
  let(:investor) { Investor.create!(email: 'fede@example.com', name: 'Fede', status: 'ACTIVE') }

  describe '.issue!' do
    it 'returns the plain token and stores only its SHA-256' do
      session, token = described_class.issue!(investor: investor, auth_method: 'google', user_agent: 'a' * 400)

      expect(token.length).to be >= 40
      expect(session.token_digest).to eq(Digest::SHA256.hexdigest(token))
      expect(session.user_agent.length).to eq(255)
      expect(session.expires_at).to be_within(1.minute).of(30.days.from_now)
    end

    it 'gives a different token each time' do
      tokens = Array.new(3) { described_class.issue!(investor: investor, auth_method: 'google').last }

      expect(tokens.uniq.size).to eq(3)
    end
  end

  describe '.find_by_token' do
    it 'finds an open session and ignores expired or revoked ones' do
      session, token = described_class.issue!(investor: investor, auth_method: 'own_password')
      expect(described_class.find_by_token(token)).to eq(session)

      session.update!(expires_at: 1.minute.ago)
      expect(described_class.find_by_token(token)).to be_nil

      session.update!(expires_at: 1.day.from_now, revoked_at: Time.current, revoked_reason: 'logout')
      expect(described_class.find_by_token(token)).to be_nil
    end

    it 'returns nil for a blank token' do
      expect(described_class.find_by_token('')).to be_nil
    end
  end

  describe '.revoke_all_for!' do
    it 'closes every open session except the one given' do
      keep, = described_class.issue!(investor: investor, auth_method: 'own_password')
      described_class.issue!(investor: investor, auth_method: 'own_password')

      expect(described_class.revoke_all_for!(investor, reason: 'password_changed', except: keep)).to eq(1)
      expect(described_class.active.where(investor: investor)).to eq([ keep ])
    end
  end

  describe '#touch_usage!' do
    it 'does not write again within the hour' do
      session, = described_class.issue!(investor: investor, auth_method: 'own_password')

      expect { session.touch_usage! }.not_to(change { session.reload.updated_at })
    end
  end

  it 'validates auth method and revoke reason' do
    session = described_class.new(investor: investor, token_digest: 'x', auth_method: 'magic', last_used_at: Time.current,
                                  expires_at: 1.day.from_now, revoked_reason: 'whatever')

    expect(session).not_to be_valid
    expect(session.errors.attribute_names).to include(:auth_method, :revoked_reason)
  end

  it 'is deleted with the investor' do
    described_class.issue!(investor: investor, auth_method: 'own_password')

    expect { investor.destroy! }.to change(described_class, :count).by(-1)
  end
end

RSpec.describe LegacyPublicApiCall, type: :model do
  it 'counts calls per day, endpoint and email' do
    2.times { described_class.record!(endpoint: 'investors#show', email: 'A@x.com', ip: '1.1.1.1', user_agent: 'ua') }
    described_class.record!(endpoint: 'wallets#index', email: '', ip: '1.1.1.1', user_agent: 'ua')
    described_class.record!(endpoint: 'wallets#index', email: '', ip: '1.1.1.2', user_agent: 'ua2')

    expect(described_class.find_by(endpoint: 'investors#show', email: 'a@x.com').calls).to eq(2)
    expect(described_class.find_by(endpoint: 'wallets#index').calls).to eq(2)
    expect(described_class.summary).to include(totalCalls: 4, emails: 1)
  end

  it 'starts a new row the next day' do
    described_class.record!(endpoint: 'investors#show', email: 'a@x.com', ip: nil, user_agent: nil)
    travel_to(1.day.from_now) do
      described_class.record!(endpoint: 'investors#show', email: 'a@x.com', ip: nil, user_agent: nil)
    end

    expect(described_class.count).to eq(2)
  end
end
