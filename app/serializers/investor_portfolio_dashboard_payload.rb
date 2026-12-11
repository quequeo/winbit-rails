# frozen_string_literal: true

# Portfolio figures shown in the admin's Inversores tab and in the investor
# app. Every return here is net of the service cost and comes from
# MonthlyReportBuilder for the current month - the same calculation as the
# monthly PDF - so the three always show the same numbers.
#
# operating_cutoff (solo la app del inversor, ver InvestorPublication): las
# operativas cargadas después de ese momento todavía no se muestran; capital y
# rendimientos quedan al cierre anterior. nil (admin) = todo lo cargado.
class InvestorPortfolioDashboardPayload
  def self.build(investor:, operating_cutoff: nil)
    new(investor:, operating_cutoff:).build
  end

  # Raw stored/gross figures only. MonthlyReportBuilder starts from these, so
  # it can't go through #build (which itself runs the builder).
  def self.gross(investor:, operating_cutoff: nil)
    new(investor:, operating_cutoff:).gross
  end

  def initialize(investor:, operating_cutoff: nil)
    @investor = investor
    @operating_cutoff = operating_cutoff
  end

  def build
    payload = gross
    return nil unless payload

    report = MonthlyReportBuilder.new(investor: investor, report_month: Date.current, operating_cutoff:).build
    summary = report[:summary]
    month_row = report[:month_row]

    payload.merge(
      netContributedUSD: summary[:net_contributed_after_withdrawals_usd].to_f,
      monthReturnNetUSD: month_row&.dig(:return_usd).to_f,
      monthReturnNetPercent: month_row&.dig(:return_percent).to_f,
      strategyReturnYtdNetUSD: summary[:accumulated_2026_usd].to_f,
      strategyReturnYtdNetPercent: summary[:accumulated_2026_percent].to_f,
      strategyReturnAllNetUSD: summary[:accumulated_since_entry_usd].to_f,
      strategyReturnAllNetPercent: summary[:accumulated_since_entry_percent].to_f,
    )
  end

  def gross
    portfolio = investor.portfolio
    return nil unless portfolio

    {
      currentBalance: unpublished_usd_out(portfolio.current_balance),
      totalInvested: portfolio.total_invested.to_f,
      accumulatedReturnUSD: unpublished_usd_out(portfolio.accumulated_return_usd),
      accumulatedReturnPercent: accumulated_return_percent(portfolio),
      annualReturnUSD: portfolio.annual_return_usd.to_f,
      annualReturnPercent: portfolio.annual_return_percent.to_f,
      strategyReturnYtdUSD: strategy_ytd_usd(portfolio),
      strategyReturnYtdPercent: strategy_ytd_percent(portfolio),
      strategyReturnYtdFrom: ytd_return&.effective_start_at&.to_date&.strftime('%Y-%m-%d'),
      strategyReturnAllUSD: strategy_all_usd(portfolio),
      strategyReturnAllPercent: strategy_all_percent(portfolio),
      strategyReturnAllFrom: all_return&.effective_start_at&.to_date&.strftime('%Y-%m-%d'),
      updatedAt: portfolio.updated_at,
    }
  end

  private

  attr_reader :investor, :operating_cutoff

  def strategy_ytd_usd(portfolio)
    return unpublished_usd_out(portfolio.strategy_return_ytd_usd) unless portfolio.strategy_return_ytd_usd.nil?

    ytd_return.pnl_usd
  end

  def strategy_ytd_percent(portfolio)
    return unpublished_percent_out(portfolio.strategy_return_ytd_percent) unless portfolio.strategy_return_ytd_percent.nil?

    ytd_return.twr_percent
  end

  def strategy_all_usd(portfolio)
    return unpublished_usd_out(portfolio.strategy_return_all_usd) unless portfolio.strategy_return_all_usd.nil?

    all_return.pnl_usd
  end

  def strategy_all_percent(portfolio)
    return unpublished_percent_out(portfolio.strategy_return_all_percent) unless portfolio.strategy_return_all_percent.nil?

    all_return.twr_percent
  end

  # Without the USD of operating results not yet published to the investor.
  def unpublished_usd_out(value)
    return value.to_f if hidden_usd.zero?

    (BigDecimal(value.to_s) - hidden_usd).round(2, :half_up).to_f
  end

  # Stored percents compound daily (DailyOperatingResultApplicator), so the
  # unpublished days are divided out.
  def unpublished_percent_out(value)
    return value.to_f if hidden_factor == 1

    (((BigDecimal('1') + (BigDecimal(value.to_s) / 100)) / hidden_factor - 1) * 100).round(4, :half_up).to_f
  end

  # Same formula as PortfolioRecalculator: (balance - total invested) / total invested.
  def accumulated_return_percent(portfolio)
    return portfolio.accumulated_return_percent.to_f if hidden_usd.zero?

    total_invested = BigDecimal(portfolio.total_invested.to_s)
    return 0.0 unless total_invested.positive?

    usd = BigDecimal(portfolio.accumulated_return_usd.to_s) - hidden_usd
    ((usd / total_invested) * 100).round(4, :half_up).to_f
  end

  def hidden_usd
    @hidden_usd ||= InvestorPublication.hidden_operating_usd(investor_id: investor.id, cutoff: operating_cutoff)
  end

  def hidden_factor
    @hidden_factor ||= InvestorPublication.hidden_operating_factor(investor_id: investor.id, cutoff: operating_cutoff)
  end

  def ytd_return
    return @ytd_return if defined?(@ytd_return)

    portfolio = investor.portfolio
    needs_ytd = portfolio.strategy_return_ytd_usd.nil? || portfolio.strategy_return_ytd_percent.nil?
    unless needs_ytd
      @ytd_return = nil
      return @ytd_return
    end

    @ytd_return = TimeWeightedReturnCalculator.for_investor(
      investor_id: investor.id,
      from: Time.zone.local(Date.current.year, 1, 1, 0, 0, 0),
      to: Time.current,
      hide_operating_after: operating_cutoff,
    )
  end

  def all_return
    return @all_return if defined?(@all_return)

    portfolio = investor.portfolio
    needs_all = portfolio.strategy_return_all_usd.nil? || portfolio.strategy_return_all_percent.nil?
    unless needs_all
      @all_return = nil
      return @all_return
    end

    @all_return = TimeWeightedReturnCalculator.for_investor(
      investor_id: investor.id,
      from: nil,
      to: Time.current,
      hide_operating_after: operating_cutoff,
    )
  end
end
