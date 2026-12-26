class AdminInvestorSerializer
  def initialize(investor, active_sessions_count: nil)
    @investor = investor
    @active_sessions_count = active_sessions_count
  end

  def as_json(*)
    {
      id: investor.id,
      email: investor.email,
      name: investor.name,
      status: investor.status,
      tradingFeeFrequency: investor.trading_fee_frequency,
      tradingFeePercentage: investor.trading_fee_percentage.to_f,
      hasPassword: investor.password_digest.present?,
      activeSessionsCount: @active_sessions_count.to_i,
      createdAt: investor.created_at,
      updatedAt: investor.updated_at,
      portfolio: portfolio_payload
    }
  end

  private

  attr_reader :investor

  def portfolio_payload
    InvestorPortfolioDashboardPayload.build(investor: investor)
  end
end
