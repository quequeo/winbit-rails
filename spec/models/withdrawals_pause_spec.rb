require 'rails_helper'

RSpec.describe WithdrawalsPause do
  let(:user) { User.create!(email: 'super@example.com', name: 'Super', role: 'SUPERADMIN') }

  it 'arranca con los retiros habilitados si no hay nada guardado' do
    expect(described_class.active?).to be false
    expect(described_class.state).to eq(paused: false, reason: nil, changed_at: nil, changed_by: nil)
  end

  it 'toma como habilitado un valor guardado que no es válido' do
    AppSetting.set(described_class::KEY, 'basura')

    expect(described_class.active?).to be false
  end

  it 'pausa y reanuda' do
    described_class.change!(paused: true, reason: 'Revisión', user: user)
    expect(described_class.active?).to be true

    described_class.change!(paused: false, reason: 'Listo', user: user)
    expect(described_class.active?).to be false
    expect(described_class.state[:reason]).to eq('Listo')
  end

  it 'rechaza un motivo demasiado largo' do
    expect {
      described_class.change!(paused: true, reason: 'a' * (described_class::REASON_MAX_LENGTH + 1), user: user)
    }.to raise_error(described_class::InvalidChange)
  end

  it 'ensure_inactive! falla solo con la pausa prendida' do
    expect { described_class.ensure_inactive! }.not_to raise_error

    described_class.change!(paused: true, reason: 'Revisión', user: user)
    expect { described_class.ensure_inactive! }.to raise_error(described_class::Active)
  end
end
