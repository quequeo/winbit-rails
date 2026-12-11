# frozen_string_literal: true

# Portfolio figures shown in the admin's Inversores tab and in the investor
# app. Every return here is net of the service cost and comes from
# MonthlyReportBuilder for the current month - the same calculation as the
# monthly PDF - so the three always show the same numbers.
#
# visible_until (solo la app del inversor, ver InvestorPublication): los
# movimientos posteriores a ese momento (operativa, ingresos, retiros,
# comisiones) todavía no se muestran. nil (admin) = todo lo cargado.
class InvestorPortfolioDashboardPayload
  def self.build(investor:, visible_until: nil)
    new(investor:, visible_until:).build
  end

  # Raw stored/gross figures only. MonthlyReportBuilder starts from these, so
  # it can't go through #build (which itself runs the builder).
  def self.gross(investor:, visible_until: nil)
    new(investor:, visible_until:).gross
  end

  def initialize(investor:, visible_until: nil)
    @investor = investor
    @visible_until = visible_until
  end

  def build
    payload = gross
    return nil unless payload

    report = MonthlyReportBuilder.new(investor: investor, report_month: Date.current, visible_until:).build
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
      currentBalance: (BigDecimal(portfolio.current_balance.to_s) - hidden_balance_delta).round(2, :half_up).to_f,
      totalInvested: visible_total_invested(portfolio).to_f,
      accumulatedReturnUSD: visible_accumulated_return_usd(portfolio).to_f,
      accumulatedReturnPercent: visible_accumulated_return_percent(portfolio),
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

  attr_reader :investor, :visible_until

  def strategy_ytd_usd(portfolio)
    return without_hidden_operating_usd(portfolio.strategy_return_ytd_usd) unless portfolio.strategy_return_ytd_usd.nil?

    ytd_return.pnl_usd
  end

  def strategy_ytd_percent(portfolio)
    return without_hidden_operating_percent(portfolio.strategy_return_ytd_percent) unless portfolio.strategy_return_ytd_percent.nil?

    ytd_return.twr_percent
  end

  def strategy_all_usd(portfolio)
    return without_hidden_operating_usd(portfolio.strategy_return_all_usd) unless portfolio.strategy_return_all_usd.nil?

    all_return.pnl_usd
  end

  def strategy_all_percent(portfolio)
    return without_hidden_operating_percent(portfolio.strategy_return_all_percent) unless portfolio.strategy_return_all_percent.nil?

    all_return.twr_percent
  end

  def nothing_hidden?
    return @nothing_hidden if defined?(@nothing_hidden)

    @nothing_hidden = visible_until.nil? ||
                      !InvestorPublication.hidden_histories(investor_id: investor.id, cutoff: visible_until).exists?
  end

  def visible_total_invested(portfolio)
    return BigDecimal(portfolio.total_invested.to_s) if nothing_hidden?

    total = BigDecimal(portfolio.total_invested.to_s) -
            InvestorPublication.hidden_total_invested_delta(investor_id: investor.id, cutoff: visible_until)
    [ total, BigDecimal('0') ].max.round(2, :half_up)
  end

  # Same formula as PortfolioRecalculator: balance - total invested.
  def visible_accumulated_return_usd(portfolio)
    return BigDecimal(portfolio.accumulated_return_usd.to_s) if nothing_hidden?

    (BigDecimal(portfolio.current_balance.to_s) - hidden_balance_delta - visible_total_invested(portfolio)).round(2, :half_up)
  end

  def visible_accumulated_return_percent(portfolio)
    return portfolio.accumulated_return_percent.to_f if nothing_hidden?

    total_invested = visible_total_invested(portfolio)
    return 0.0 unless total_invested.positive?

    ((visible_accumulated_return_usd(portfolio) / total_invested) * 100).round(4, :half_up).to_f
  end

  # Stored strategy figures compound every operating result
  # (DailyOperatingResultApplicator), so the unpublished ones are taken out.
  def without_hidden_operating_usd(value)
    return value.to_f if nothing_hidden?

    hidden = InvestorPublication.hidden_operating_usd(investor_id: investor.id, cutoff: visible_until)
    (BigDecimal(value.to_s) - hidden).round(2, :half_up).to_f
  end

  def without_hidden_operating_percent(value)
    return value.to_f if nothing_hidden?

    factor = InvestorPublication.hidden_operating_factor(investor_id: investor.id, cutoff: visible_until)
    (((BigDecimal('1') + (BigDecimal(value.to_s) / 100)) / factor - 1) * 100).round(4, :half_up).to_f
  end

  def hidden_balance_delta
    return BigDecimal('0') if nothing_hidden?

    @hidden_balance_delta ||= InvestorPublication.hidden_balance_delta(investor_id: investor.id, cutoff: visible_until)
  end

  def twr_until
    visible_until ? [ Time.current, visible_until ].min : Time.current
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
      to: twr_until,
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
      to: twr_until,
    )
  end
end
