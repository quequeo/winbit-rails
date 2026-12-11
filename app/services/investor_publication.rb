# frozen_string_literal: true

require 'bigdecimal'

# Lo que ve el inversor (winbit-app y API pública) se actualiza una vez por
# día, a las 19:00 de Argentina: la operativa diaria recién se publica a esa
# hora, aunque se cargue antes en el admin. Antes de las 19:00 el inversor ve
# todo al cierre del día anterior, sin la operativa de hoy. Los ingresos,
# retiros y comisiones no dependen de la operativa y se ven al aprobarse.
#
# El admin y el PDF mensual no pasan por acá: ven la operativa apenas se carga.
module InvestorPublication
  ZONE = ActiveSupport::TimeZone['America/Argentina/Buenos_Aires']
  PUBLISH_HOUR = 19

  module_function

  # Último día cuya operativa ya ve el inversor.
  def published_through(now = Time.current)
    local = now.in_time_zone(ZONE)
    local.hour >= PUBLISH_HOUR ? local.to_date : local.to_date - 1
  end

  # Las operativas (PortfolioHistory OPERATING_RESULT, fechadas a las 17:00 de
  # su día en Time.zone) posteriores a este momento todavía no se publican.
  def operating_cutoff(now = Time.current)
    published_through(now).in_time_zone.end_of_day
  end

  def hidden_operating_results(investor_id:, cutoff:)
    PortfolioHistory.where(investor_id: investor_id, event: 'OPERATING_RESULT', status: 'COMPLETED')
                    .where('date > ?', cutoff)
  end

  # USD de las operativas sin publicar del inversor (opcionalmente, solo las
  # fechadas hasta `up_to`).
  def hidden_operating_usd(investor_id:, cutoff:, up_to: nil)
    return BigDecimal('0') if cutoff.nil?

    scope = hidden_operating_results(investor_id: investor_id, cutoff: cutoff)
    scope = scope.where('date <= ?', up_to) if up_to
    BigDecimal(scope.sum(:amount).to_s)
  end

  # Producto de (1 + %) de las operativas sin publicar que se le aplicaron al
  # inversor, para desandar los rendimientos compuestos guardados en Portfolio.
  def hidden_operating_factor(investor_id:, cutoff:)
    return BigDecimal('1') if cutoff.nil?

    dates = hidden_operating_results(investor_id: investor_id, cutoff: cutoff).pluck(:date).map(&:to_date).uniq
    return BigDecimal('1') if dates.empty?

    DailyOperatingResult.where(date: dates).pluck(:percent).reduce(BigDecimal('1')) do |acc, pct|
      acc * (BigDecimal('1') + (BigDecimal(pct.to_s) / 100))
    end
  end
end
