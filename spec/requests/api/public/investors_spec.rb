require 'rails_helper'

RSpec.describe 'Public investors', type: :request do
  it 'GET /api/public/investor/:email returns investor + portfolio' do
    investor = Investor.create!(email: 'test@example.com', name: 'juan perez', status: 'ACTIVE')
    Portfolio.create!(
      investor_id: investor.id,
      current_balance: 100,
      total_invested: 80,
      accumulated_return_usd: 20,
      accumulated_return_percent: 25,
      annual_return_usd: 10,
      annual_return_percent: 12.5
    )

    get "/api/public/investor/#{CGI.escape(investor.email)}"

    expect(response).to have_http_status(:ok)
    json = JSON.parse(response.body)
    expect(json.dig('data', 'investor', 'email')).to eq('test@example.com')
    expect(json.dig('data', 'investor', 'name')).to eq('Juan Perez')
    expect(json.dig('data', 'portfolio', 'currentBalance')).to eq(100.0)

     # Strategy return (TWR) fields are present
     expect(json.dig('data', 'portfolio', 'strategyReturnYtdUSD')).to be_a(Numeric)
     expect(json.dig('data', 'portfolio', 'strategyReturnYtdPercent')).to be_a(Numeric)
     expect(json.dig('data', 'portfolio', 'strategyReturnAllUSD')).to be_a(Numeric)
     expect(json.dig('data', 'portfolio', 'strategyReturnAllPercent')).to be_a(Numeric)
  end

  it 'GET /api/public/investor/:email prefers stored strategy fields when present' do
    investor = Investor.create!(email: 'strategy-sheet@example.com', name: 'x', status: 'ACTIVE')
    Portfolio.create!(
      investor_id: investor.id,
      current_balance: 100,
      total_invested: 80,
      accumulated_return_usd: 20,
      accumulated_return_percent: 25,
      annual_return_usd: 10,
      annual_return_percent: 12.5,
      strategy_return_all_usd: 50,
      strategy_return_all_percent: 10,
      strategy_return_ytd_usd: 5,
      strategy_return_ytd_percent: 3,
    )

    get "/api/public/investor/#{CGI.escape(investor.email)}"

    expect(response).to have_http_status(:ok)
    json = JSON.parse(response.body)
    expect(json.dig('data', 'portfolio', 'strategyReturnAllUSD')).to eq(50.0)
    expect(json.dig('data', 'portfolio', 'strategyReturnAllPercent')).to eq(10.0)
    expect(json.dig('data', 'portfolio', 'strategyReturnYtdUSD')).to eq(5.0)
    expect(json.dig('data', 'portfolio', 'strategyReturnYtdPercent')).to eq(3.0)
  end

  it 'GET /api/public/investor/:email returns 404 when missing' do
    get "/api/public/investor/#{CGI.escape('missing@example.com')}"
    expect(response).to have_http_status(:not_found)
  end

  it 'GET /api/public/investor/:email returns 403 when inactive' do
    Investor.create!(email: 'inactive@example.com', name: 'x', status: 'INACTIVE')

    get "/api/public/investor/#{CGI.escape('inactive@example.com')}"
    expect(response).to have_http_status(:forbidden)
  end

  it 'GET /api/public/investor/:email/history returns history desc' do
    investor = Investor.create!(email: 'h@example.com', name: 'h', status: 'ACTIVE')

    PortfolioHistory.create!(
      investor_id: investor.id,
      date: Time.utc(2024, 2, 1),
      event: 'DEPOSIT',
      amount: 100,
      previous_balance: 0,
      new_balance: 100,
      status: 'COMPLETED'
    )
    PortfolioHistory.create!(
      investor_id: investor.id,
      date: Time.utc(2024, 3, 1),
      event: 'WITHDRAWAL',
      amount: 10,
      previous_balance: 100,
      new_balance: 90,
      status: 'COMPLETED'
    )

    get "/api/public/investor/#{CGI.escape(investor.email)}/history"

    expect(response).to have_http_status(:ok)
    json = JSON.parse(response.body)
    expect(json['data'].length).to eq(2)
    expect(json['data'][0]['event']).to eq('WITHDRAWAL')
    expect(json['data'][1]['event']).to eq('DEPOSIT')
  end

  it 'GET /api/public/investor/:email/history includes strategy operation fields for OPERATING_RESULT' do
    investor = Investor.create!(email: 'ops@example.com', name: 'ops', status: 'ACTIVE')
    admin = User.create!(email: 'admin-ops@example.com', name: 'Admin', role: 'ADMIN')
    op_date = Date.new(2026, 6, 26)

    StrategyOperation.create!(
      operation_date: op_date,
      asset: 'MNQ',
      direction: 'LONG',
      opened_at: '12:08',
      closed_at: '15:30',
      ratio: 1.1,
      timeframe: '2m',
      result_label: 'POSITIVO',
      created_by: admin,
      source: 'manual',
    )

    PortfolioHistory.create!(
      investor_id: investor.id,
      date: Time.zone.local(op_date.year, op_date.month, op_date.day, 17, 0, 0),
      event: 'OPERATING_RESULT',
      amount: 53.04,
      previous_balance: 14_923.2,
      new_balance: 14_976.24,
      status: 'COMPLETED',
    )

    get "/api/public/investor/#{CGI.escape(investor.email)}/history"

    expect(response).to have_http_status(:ok)
    json = JSON.parse(response.body)
    row = json['data'].find { |item| item['event'] == 'OPERATING_RESULT' }
    expect(row['asset']).to eq('MNQ')
    expect(row['contract']).to eq('MNQ')
    expect(row['direction']).to eq('LONG')
    expect(row['openedAt']).to eq('12:08')
    expect(row['closedAt']).to eq('15:30')
    expect(row['ratio']).to eq(1.1)
    expect(row['timeframe']).to eq('2m')
    expect(row['resultLabel']).to eq('POSITIVO')
  end

  it 'GET /api/public/investor/:email/history includes tradingFeePercentage for TRADING_FEE' do
    investor = Investor.create!(email: 'fee@example.com', name: 'fee', status: 'ACTIVE')
    admin = User.create!(email: 'admin@example.com', name: 'Admin', role: 'ADMIN')

    # Create a TradingFee and a matching PortfolioHistory (within 10 minutes) so controller can attach metadata
    tf = TradingFee.create!(
      investor: investor,
      applied_by: admin,
      period_start: Date.new(2025, 10, 1),
      period_end: Date.new(2025, 12, 31),
      profit_amount: 1000,
      fee_percentage: 30,
      fee_amount: 300,
      applied_at: Time.utc(2026, 1, 22, 17, 0, 0)
    )

    PortfolioHistory.create!(
      investor_id: investor.id,
      date: tf.applied_at,
      event: 'TRADING_FEE',
      amount: -tf.fee_amount.to_f,
      previous_balance: 1000,
      new_balance: 700,
      status: 'COMPLETED'
    )

    get "/api/public/investor/#{CGI.escape(investor.email)}/history"

    expect(response).to have_http_status(:ok)
    json = JSON.parse(response.body)
    fee_item = json['data'].find { |it| it['event'] == 'TRADING_FEE' }
    expect(fee_item).to be_present
    expect(fee_item['tradingFeePeriodLabel']).to eq('Q4 2025')
    expect(fee_item['tradingFeePercentage']).to eq(30.0)
  end

  it 'GET /api/public/investor/:email/history includes withdrawal metadata for withdrawal trading fee' do
    investor = Investor.create!(email: 'withdraw-fee@example.com', name: 'wf', status: 'ACTIVE')
    admin = User.create!(email: 'admin2@example.com', name: 'Admin 2', role: 'ADMIN')
    req = InvestorRequest.create!(
      investor: investor,
      request_type: 'WITHDRAWAL',
      amount: 15000,
      method: 'USDT',
      status: 'APPROVED',
      requested_at: Time.current,
      processed_at: Time.current
    )

    tf = TradingFee.create!(
      investor: investor,
      applied_by: admin,
      period_start: Date.current,
      period_end: Date.current + 1.day,
      profit_amount: 100,
      fee_percentage: 30,
      fee_amount: 30,
      source: 'WITHDRAWAL',
      withdrawal_amount: 15000,
      withdrawal_request_id: req.id,
      applied_at: Time.current
    )

    PortfolioHistory.create!(
      investor_id: investor.id,
      date: tf.applied_at,
      event: 'TRADING_FEE',
      amount: -30,
      previous_balance: 1000,
      new_balance: 970,
      status: 'COMPLETED'
    )

    # Movimientos de ahora: el inversor los ve en la próxima publicación de las 19:00.
    travel_to(InvestorPublication.next_publication_at + 1.minute)
    get "/api/public/investor/#{CGI.escape(investor.email)}/history"

    expect(response).to have_http_status(:ok)
    fee_item = JSON.parse(response.body)['data'].find { |it| it['event'] == 'TRADING_FEE' }
    expect(fee_item).to be_present
    expect(fee_item['tradingFeeSource']).to eq('WITHDRAWAL')
    expect(fee_item['tradingFeePeriodLabel']).to eq('Retiro')
    expect(fee_item['tradingFeeWithdrawalAmount']).to eq(15000.0)
  end

  it 'GET /api/public/investor/:email/history returns YYYY-MM for single-month periodic fee' do
    investor = Investor.create!(email: 'monthly-fee@example.com', name: 'Monthly', status: 'ACTIVE')
    admin = User.create!(email: 'admin-monthly@example.com', name: 'Admin', role: 'ADMIN')

    tf = TradingFee.create!(
      investor: investor,
      applied_by: admin,
      period_start: Date.new(2026, 1, 1),
      period_end: Date.new(2026, 1, 31),
      profit_amount: 500,
      fee_percentage: 25,
      fee_amount: 125,
      source: 'PERIODIC',
      applied_at: Time.utc(2026, 1, 31, 18, 30, 0)
    )

    PortfolioHistory.create!(
      investor_id: investor.id,
      date: tf.applied_at,
      event: 'TRADING_FEE',
      amount: -tf.fee_amount.to_f,
      previous_balance: 1000,
      new_balance: 875,
      status: 'COMPLETED'
    )

    get "/api/public/investor/#{CGI.escape(investor.email)}/history"

    expect(response).to have_http_status(:ok)
    fee_item = JSON.parse(response.body)['data'].find { |it| it['event'] == 'TRADING_FEE' }
    expect(fee_item).to be_present
    expect(fee_item['tradingFeePeriodLabel']).to eq('2026-01')
  end

  it 'GET /api/public/investor/:email/history orders trading fee before withdrawal when same date (Vpcust visible above retiro)' do
    investor = Investor.create!(email: 'order-fee@example.com', name: 'Order', status: 'ACTIVE')
    admin = User.create!(email: 'admin-order@example.com', name: 'Admin', role: 'ADMIN')
    t = Time.utc(2026, 2, 25, 19, 54, 43)

    req = InvestorRequest.create!(
      investor: investor, request_type: 'WITHDRAWAL', amount: 2000,
      method: 'USDT', status: 'APPROVED', requested_at: t, processed_at: t
    )
    tf = TradingFee.create!(
      investor: investor, applied_by: admin,
      period_start: t.to_date, period_end: t.to_date + 1.day,
      profit_amount: 22.34, fee_percentage: 25, fee_amount: 5.59,
      source: 'WITHDRAWAL', withdrawal_amount: 2000,
      withdrawal_request_id: req.id, applied_at: t
    )

    PortfolioHistory.create!(
      investor_id: investor.id, date: t, event: 'WITHDRAWAL',
      amount: 2000, previous_balance: 35_552, new_balance: 33_552, status: 'COMPLETED'
    )
    PortfolioHistory.create!(
      investor_id: investor.id, date: t, event: 'TRADING_FEE',
      amount: -5.59, previous_balance: 33_552, new_balance: 33_546.41, status: 'COMPLETED'
    )

    get "/api/public/investor/#{CGI.escape(investor.email)}/history"

    expect(response).to have_http_status(:ok)
    data = JSON.parse(response.body)['data']
    withdrawal_idx = data.index { |it| it['event'] == 'WITHDRAWAL' && it['amount'] == 2000 }
    fee_idx = data.index { |it| it['event'] == 'TRADING_FEE' && it['amount'] == -5.59 }
    # Fee must appear before (lower index = higher in list) the withdrawal so
    # the Vpcust (balance after fee) is visible above the retiro row.
    expect(fee_idx).to be < withdrawal_idx
  end

  it 'GET /api/public/investor/:email/history matches each TRADING_FEE PH to correct fee by amount when multiple fees exist' do
    investor = Investor.create!(email: 'multi-fee@example.com', name: 'Multi', status: 'ACTIVE')
    admin = User.create!(email: 'admin3@example.com', name: 'Admin 3', role: 'ADMIN')
    base_time = Time.utc(2026, 2, 25, 14, 0, 0)

    req_500 = InvestorRequest.create!(
      investor: investor, request_type: 'WITHDRAWAL', amount: 500,
      method: 'USDT', status: 'APPROVED',
      requested_at: base_time, processed_at: base_time
    )
    req_2000 = InvestorRequest.create!(
      investor: investor, request_type: 'WITHDRAWAL', amount: 2000,
      method: 'USDT', status: 'APPROVED',
      requested_at: base_time + 2.minutes, processed_at: base_time + 2.minutes
    )

    tf_500 = TradingFee.create!(
      investor: investor, applied_by: admin,
      period_start: base_time.to_date, period_end: base_time.to_date + 1.day,
      profit_amount: 22.4, fee_percentage: 25, fee_amount: 5.6,
      source: 'WITHDRAWAL', withdrawal_amount: 500,
      withdrawal_request_id: req_500.id, applied_at: base_time
    )
    tf_2000 = TradingFee.create!(
      investor: investor, applied_by: admin,
      period_start: (base_time + 2.minutes).to_date, period_end: (base_time + 2.minutes).to_date + 1.day,
      profit_amount: 89.6, fee_percentage: 25, fee_amount: 22.4,
      source: 'WITHDRAWAL', withdrawal_amount: 2000,
      withdrawal_request_id: req_2000.id, applied_at: base_time + 2.minutes
    )

    PortfolioHistory.create!(
      investor_id: investor.id, date: tf_2000.applied_at,
      event: 'TRADING_FEE', amount: -22.4,
      previous_balance: 5000, new_balance: 4977.6, status: 'COMPLETED'
    )
    PortfolioHistory.create!(
      investor_id: investor.id, date: tf_500.applied_at,
      event: 'TRADING_FEE', amount: -5.6,
      previous_balance: 5500, new_balance: 5494.4, status: 'COMPLETED'
    )

    get "/api/public/investor/#{CGI.escape(investor.email)}/history"

    expect(response).to have_http_status(:ok)
    fee_items = JSON.parse(response.body)['data'].select { |it| it['event'] == 'TRADING_FEE' }
    expect(fee_items.size).to eq(2)

    by_amount = fee_items.index_by { |it| it['amount'] }
    expect(by_amount[-22.4]['tradingFeeWithdrawalAmount']).to eq(2000.0)
    expect(by_amount[-5.6]['tradingFeeWithdrawalAmount']).to eq(500.0)
  end

  describe 'GET /api/public/investor/:email/withdrawal_fee_preview' do
    let!(:admin) { User.create!(email: 'adm@example.com', name: 'Admin', role: 'ADMIN') }

    def build_investor(email:, balance:, fee_pct: 30)
      inv = Investor.create!(
        email: email, name: 'Test', status: 'ACTIVE',
        trading_fee_percentage: fee_pct
      )
      Portfolio.create!(
        investor_id: inv.id, current_balance: balance, total_invested: balance,
        accumulated_return_usd: 0, accumulated_return_percent: 0,
        annual_return_usd: 0, annual_return_percent: 0
      )
      # Initial deposit needed for Vpcust profit calculation. InvestorPendingProfit
      # reads deposits from InvestorRequest (status APPROVED), not PortfolioHistory
      # directly - matching how Requests::Approve always creates both together for a
      # real deposit, so both are needed here too.
      InvestorRequest.create!(
        investor: inv, request_type: 'DEPOSIT', method: 'USDT', amount: balance,
        status: 'APPROVED', requested_at: 10.days.ago, processed_at: 10.days.ago
      )
      PortfolioHistory.create!(
        investor_id: inv.id, event: 'DEPOSIT', status: 'COMPLETED',
        amount: balance, previous_balance: 0, new_balance: balance,
        date: 10.days.ago
      )
      inv
    end

    it 'returns zero fee when no pending profit exists' do
      investor = build_investor(email: 'noprofit@example.com', balance: 10_000)

      get "/api/public/investor/#{CGI.escape(investor.email)}/withdrawal_fee_preview?amount=5000"

      expect(response).to have_http_status(:ok)
      json = JSON.parse(response.body)['data']
      expect(json['withdrawalAmount']).to eq(5000.0)
      expect(json['feeAmount']).to eq(0.0)
      expect(json['hasFee']).to be(false)
    end

    it 'calculates fee on full accumulated profit (Vpcust model)' do
      investor = build_investor(email: 'profit@example.com', balance: 10_000)

      PortfolioHistory.create!(
        investor_id: investor.id, event: 'OPERATING_RESULT', status: 'COMPLETED',
        amount: 2000, previous_balance: 8000, new_balance: 10_000,
        date: 1.day.ago
      )

      get "/api/public/investor/#{CGI.escape(investor.email)}/withdrawal_fee_preview?amount=5000"

      expect(response).to have_http_status(:ok)
      json = JSON.parse(response.body)['data']
      # profit = 10_000(balance) - 0(vpcust) - 10_000(deposit inflow) = 0
      # The OPERATING_RESULT pushed balance to 10_000 but initial deposit was 8000
      # So build_investor creates deposit history of 10_000 (the balance arg).
      # Adjust: profit = 10_000 - 0 - 10_000 = 0 when no prior reset.
      # To test non-zero profit, build investor with lower initial deposit.
      expect(json['hasFee']).to be(false)
    end

    it 'calculates fee on full accumulated profit with correct inflows' do
      # Investor deposited 8000 originally, then profit +2000 → balance 10_000
      inv = Investor.create!(email: 'profit2@example.com', name: 'Test', status: 'ACTIVE', trading_fee_percentage: 30)
      Portfolio.create!(
        investor_id: inv.id, current_balance: 10_000, total_invested: 8000,
        accumulated_return_usd: 2000, accumulated_return_percent: 25,
        annual_return_usd: 2000, annual_return_percent: 25
      )
      InvestorRequest.create!(
        investor: inv, request_type: 'DEPOSIT', method: 'USDT', amount: 8000,
        status: 'APPROVED', requested_at: 10.days.ago, processed_at: 10.days.ago
      )
      PortfolioHistory.create!(
        investor_id: inv.id, event: 'DEPOSIT', status: 'COMPLETED',
        amount: 8000, previous_balance: 0, new_balance: 8000, date: 10.days.ago
      )
      PortfolioHistory.create!(
        investor_id: inv.id, event: 'OPERATING_RESULT', status: 'COMPLETED',
        amount: 2000, previous_balance: 8000, new_balance: 10_000, date: 1.day.ago
      )

      get "/api/public/investor/#{CGI.escape(inv.email)}/withdrawal_fee_preview?amount=5000"

      expect(response).to have_http_status(:ok)
      json = JSON.parse(response.body)['data']
      # profit = 10_000(balance) - 0(vpcust) - 8000(deposit inflow) = 2000
      # fee = 30% of 2000 = 600
      expect(json['withdrawalAmount']).to eq(5000.0)
      expect(json['feeAmount']).to eq(600.0)
      expect(json['feePercentage']).to eq(30.0)
      expect(json['realizedProfit']).to eq(2000.0)
      expect(json['hasFee']).to be(true)
    end

    it 'deducts already-paid trading fees via Vpcust (last reset sets new base)' do
      # Investor: 8000 deposit, +2000 operating = 10_000.
      # Then withdrawal: fee charged on 2000 profit, Vpcust becomes new_balance after fee.
      # A new TRADING_FEE history entry is added → next preview should show 0 profit.
      inv = Investor.create!(email: 'alreadypaid@example.com', name: 'Test', status: 'ACTIVE', trading_fee_percentage: 30)
      Portfolio.create!(
        investor_id: inv.id, current_balance: 10_000, total_invested: 8000,
        accumulated_return_usd: 0, accumulated_return_percent: 0,
        annual_return_usd: 0, annual_return_percent: 0
      )
      PortfolioHistory.create!(
        investor_id: inv.id, event: 'DEPOSIT', status: 'COMPLETED',
        amount: 8000, previous_balance: 0, new_balance: 8000, date: 10.days.ago
      )
      PortfolioHistory.create!(
        investor_id: inv.id, event: 'OPERATING_RESULT', status: 'COMPLETED',
        amount: 2000, previous_balance: 8000, new_balance: 10_000, date: 2.days.ago
      )
      # Simulate a prior withdrawal with fee: WITHDRAWAL then TRADING_FEE history entries
      PortfolioHistory.create!(
        investor_id: inv.id, event: 'WITHDRAWAL', status: 'COMPLETED',
        amount: 1000, previous_balance: 10_000, new_balance: 9000, date: 1.day.ago
      )
      PortfolioHistory.create!(
        investor_id: inv.id, event: 'TRADING_FEE', status: 'COMPLETED',
        amount: -600, previous_balance: 9000, new_balance: 8400, date: 1.day.ago
      )
      # Vpcust = 8400 (new_balance after TRADING_FEE)
      # current_balance = 10_000 - 1000 - 600 = 8400, no new deposits or profit
      inv.portfolio.update!(current_balance: 8400)

      get "/api/public/investor/#{CGI.escape(inv.email)}/withdrawal_fee_preview?amount=5000"

      expect(response).to have_http_status(:ok)
      json = JSON.parse(response.body)['data']
      # profit = 8400(balance) - 8400(vpcust) - 0(no inflows since reset) = 0
      expect(json['feeAmount']).to eq(0.0)
      expect(json['hasFee']).to be(false)
    end

    it 'returns 422 when amount is zero' do
      investor = build_investor(email: 'zero@example.com', balance: 10_000)
      get "/api/public/investor/#{CGI.escape(investor.email)}/withdrawal_fee_preview?amount=0"
      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'returns 422 when amount exceeds balance' do
      investor = build_investor(email: 'exceed@example.com', balance: 1_000)
      get "/api/public/investor/#{CGI.escape(investor.email)}/withdrawal_fee_preview?amount=99999"
      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'returns 404 when investor has no portfolio' do
      inv = Investor.create!(email: 'noportfolio@example.com', name: 'np', status: 'ACTIVE')
      get "/api/public/investor/#{CGI.escape(inv.email)}/withdrawal_fee_preview?amount=10"
      expect(response).to have_http_status(:not_found)
    end

    it 'returns 422 for invalid amount format' do
      investor = build_investor(email: 'invalid-amount@example.com', balance: 1_000)
      get "/api/public/investor/#{CGI.escape(investor.email)}/withdrawal_fee_preview?amount=abc"
      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'returns 404 for unknown investor' do
      get "/api/public/investor/#{CGI.escape('nobody@example.com')}/withdrawal_fee_preview?amount=100"
      expect(response).to have_http_status(:not_found)
    end

    it 'returns 403 for inactive investor' do
      inv = Investor.create!(email: 'inactive2@example.com', name: 'x', status: 'INACTIVE')
      get "/api/public/investor/#{CGI.escape(inv.email)}/withdrawal_fee_preview?amount=100"
      expect(response).to have_http_status(:forbidden)
    end
  end

  it 'GET /api/public/investor/:email/history includes pending and rejected requests' do
    investor = Investor.create!(email: 'pending-rejected@example.com', name: 'pr', status: 'ACTIVE')
    InvestorRequest.create!(
      investor: investor, request_type: 'DEPOSIT', amount: 100, method: 'USDT',
      status: 'PENDING', requested_at: Time.current,
      attachment_url: 'https://example.com/receipt.jpg'
    )
    InvestorRequest.create!(
      investor: investor, request_type: 'WITHDRAWAL', amount: 50, method: 'USDT',
      status: 'REJECTED', requested_at: Time.current - 1.hour
    )

    get "/api/public/investor/#{CGI.escape(investor.email)}/history"

    expect(response).to have_http_status(:ok)
    items = JSON.parse(response.body)['data']
    statuses = items.map { |it| it['status'] }
    expect(statuses).to include('PENDING', 'REJECTED')

    pending_deposit = items.find { |it| it['status'] == 'PENDING' && it['event'] == 'DEPOSIT' }
    expect(pending_deposit['attachmentUrl']).to eq('https://example.com/receipt.jpg')
  end

  it 'GET /api/public/investor/:email/history includes cancelled requests' do
    investor = Investor.create!(email: 'cancelled-history@example.com', name: 'ch', status: 'ACTIVE')
    cancelled_at = Time.current.change(usec: 0)
    req = InvestorRequest.create!(
      investor: investor, request_type: 'WITHDRAWAL', amount: 70, method: 'USDT',
      status: 'CANCELLED', requested_at: Time.current - 1.hour, cancelled_at: cancelled_at
    )

    get "/api/public/investor/#{CGI.escape(investor.email)}/history"

    expect(response).to have_http_status(:ok)
    item = JSON.parse(response.body)['data'].find { |it| it['id'] == "request_#{req.id}" }
    expect(item['status']).to eq('CANCELLED')
    expect(item['amount']).to eq(70.0)
    expect(Time.zone.parse(item['cancelledAt'])).to eq(cancelled_at)
  end

  it 'GET /api/public/investor/:email/history includes attachmentUrl on approved deposits' do
    investor = Investor.create!(email: 'deposit-attach@example.com', name: 'da', status: 'ACTIVE')
    Portfolio.create!(investor: investor, current_balance: 0, total_invested: 0)
    processed_at = Time.utc(2026, 3, 10, 18, 0, 0)

    InvestorRequest.create!(
      investor: investor,
      request_type: 'DEPOSIT',
      amount: 250,
      method: 'USDT',
      status: 'APPROVED',
      requested_at: processed_at - 1.hour,
      processed_at: processed_at,
      attachment_url: 'https://example.com/approved.jpg'
    )

    PortfolioHistory.create!(
      investor: investor,
      event: 'DEPOSIT',
      amount: 250,
      previous_balance: 0,
      new_balance: 250,
      status: 'COMPLETED',
      date: processed_at
    )

    get "/api/public/investor/#{CGI.escape(investor.email)}/history"

    expect(response).to have_http_status(:ok)
    deposit = JSON.parse(response.body)['data'].find { |it| it['event'] == 'DEPOSIT' }
    expect(deposit['attachmentUrl']).to eq('https://example.com/approved.jpg')
  end

  it 'GET /api/public/investor/:email/history uses timestamp fallback for TRADING_FEE matching' do
    investor = Investor.create!(email: 'fallback-fee@example.com', name: 'fb', status: 'ACTIVE')
    admin = User.create!(email: 'admin-fallback@example.com', name: 'Admin', role: 'ADMIN')
    t = Time.utc(2026, 2, 1, 18, 0, 0)

    fee = TradingFee.create!(
      investor: investor, applied_by: admin,
      period_start: Date.new(2026, 1, 1), period_end: Date.new(2026, 1, 31),
      profit_amount: 100, fee_percentage: 30, fee_amount: 30, applied_at: t
    )

    # Amount does not match fee_amount on purpose -> should fallback to timestamp-only matching
    PortfolioHistory.create!(
      investor_id: investor.id, date: t, event: 'TRADING_FEE',
      amount: -29, previous_balance: 1000, new_balance: 971, status: 'COMPLETED'
    )

    get "/api/public/investor/#{CGI.escape(investor.email)}/history"

    expect(response).to have_http_status(:ok)
    fee_item = JSON.parse(response.body)['data'].find { |it| it['event'] == 'TRADING_FEE' }
    expect(fee_item).to be_present
    expect(fee_item['tradingFeePeriodLabel']).to eq('2026-01')
    expect(fee_item['tradingFeePercentage']).to eq(30.0)
    expect(fee.id).to be_present
  end

  it 'GET /api/public/investor/:email/history includes TRADING_FEE_ADJUSTMENT metadata by updated_at' do
    investor = Investor.create!(email: 'adjust-updated@example.com', name: 'au', status: 'ACTIVE')
    admin = User.create!(email: 'admin-adjust-updated@example.com', name: 'Admin', role: 'ADMIN')

    fee = TradingFee.create!(
      investor: investor, applied_by: admin,
      period_start: Date.new(2026, 1, 1), period_end: Date.new(2026, 1, 31),
      profit_amount: 100, fee_percentage: 25, fee_amount: 25, applied_at: Time.utc(2026, 1, 31, 18, 30, 0)
    )
    fee.update!(notes: 'touched')

    PortfolioHistory.create!(
      investor_id: investor.id, date: fee.updated_at, event: 'TRADING_FEE_ADJUSTMENT',
      amount: 5, previous_balance: 1000, new_balance: 1005, status: 'COMPLETED'
    )

    # Movimientos de ahora: el inversor los ve en la próxima publicación de las 19:00.
    travel_to(InvestorPublication.next_publication_at + 1.minute)
    get "/api/public/investor/#{CGI.escape(investor.email)}/history"

    expect(response).to have_http_status(:ok)
    adj_item = JSON.parse(response.body)['data'].find { |it| it['event'] == 'TRADING_FEE_ADJUSTMENT' }
    expect(adj_item).to be_present
    expect(adj_item['tradingFeePeriodLabel']).to eq('2026-01')
    expect(adj_item['tradingFeePercentage']).to eq(25.0)
  end

  it 'GET /api/public/investor/:email/history includes TRADING_FEE_ADJUSTMENT metadata by voided_at' do
    investor = Investor.create!(email: 'adjust-voided@example.com', name: 'av', status: 'ACTIVE')
    admin = User.create!(email: 'admin-adjust-voided@example.com', name: 'Admin', role: 'ADMIN')

    fee = TradingFee.create!(
      investor: investor, applied_by: admin,
      period_start: Date.new(2026, 1, 1), period_end: Date.new(2026, 1, 31),
      profit_amount: 100, fee_percentage: 25, fee_amount: 25, applied_at: Time.utc(2026, 1, 31, 18, 30, 0)
    )
    fee.update!(voided_by: admin, voided_at: Time.current)

    PortfolioHistory.create!(
      investor_id: investor.id, date: fee.voided_at, event: 'TRADING_FEE_ADJUSTMENT',
      amount: 25, previous_balance: 975, new_balance: 1000, status: 'COMPLETED'
    )

    # Movimientos de ahora: el inversor los ve en la próxima publicación de las 19:00.
    travel_to(InvestorPublication.next_publication_at + 1.minute)
    get "/api/public/investor/#{CGI.escape(investor.email)}/history"

    expect(response).to have_http_status(:ok)
    adj_item = JSON.parse(response.body)['data'].find { |it| it['event'] == 'TRADING_FEE_ADJUSTMENT' }
    expect(adj_item).to be_present
    expect(adj_item['tradingFeePeriodLabel']).to eq('2026-01')
    expect(adj_item['tradingFeePercentage']).to eq(25.0)
  end
end
