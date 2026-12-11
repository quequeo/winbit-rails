module Api
  module Public
    class InvestorsController < BaseController
      def show
        email = CGI.unescape(params[:email].to_s)

        investor = find_investor_by_email(email: email, includes: [:portfolio], message: 'Investor not found')
        return unless investor
        return unless require_active_investor!(investor, message: 'Investor is not active')

        now = Time.current
        year_start = Time.zone.local(Date.current.year, 1, 1, 0, 0, 0)
        # Todo lo que pasó después de las últimas 19:00 se ve en la próxima (InvestorPublication).
        visible_until = InvestorPublication.cutoff(now)
        twr_to = [ now, visible_until ].min

        ytd_return = TimeWeightedReturnCalculator.for_investor(investor_id: investor.id, from: year_start, to: twr_to)
        all_return = TimeWeightedReturnCalculator.for_investor(investor_id: investor.id, from: nil, to: twr_to)

        render json: {
          data: PublicInvestorShowSerializer.new(
            investor: investor,
            formatted_name: format_name(investor.name),
            ytd_return: ytd_return,
            all_return: all_return,
            visible_until: visible_until,
            now: now
          ).as_json
        }
      end

      def withdrawal_fee_preview
        email = CGI.unescape(params[:email].to_s)

        investor = find_investor_by_email(email: email, includes: [:portfolio], message: 'Investor not found')
        return unless investor
        return unless require_active_investor!(investor, message: 'Investor is not active')

        amount = BigDecimal(params[:amount].to_s)
        if amount <= 0
          render json: { error: 'El monto debe ser mayor a cero' }, status: :unprocessable_content
          return
        end

        portfolio = investor.portfolio
        unless portfolio
          render json: { error: 'Portfolio no encontrado' }, status: :not_found
          return
        end

        current_balance = BigDecimal(portfolio.current_balance.to_s)
        available = InvestorPublication.withdrawable_usd(
          investor: investor, excluding_request_id: params[:replacesRequestId].presence
        )
        if amount > available
          render json: { error: 'El monto supera el saldo disponible' }, status: :unprocessable_content
          return
        end

        fee_percentage = BigDecimal(investor.trading_fee_percentage.to_s)
        pending_profit = preview_pending_profit(investor, current_balance: current_balance)

        realized_profit = BigDecimal('0')
        fee_amount = BigDecimal('0')

        if pending_profit.positive?
          # Fee is charged on the full accumulated profit (Vpcust model), not proportional to withdrawal.
          realized_profit = pending_profit
          fee_amount = (realized_profit * (fee_percentage / 100)).round(2, :half_up)
        end

        render json: {
          data: {
            withdrawalAmount: amount.to_f,
            feeAmount: fee_amount.to_f,
            feePercentage: fee_percentage.to_f,
            realizedProfit: realized_profit.to_f,
            pendingProfit: pending_profit.to_f,
            hasFee: fee_amount.positive?
          }
        }
      rescue ArgumentError
        render json: { error: 'Monto inválido' }, status: :unprocessable_content
      end

      def history
        email = CGI.unescape(params[:email].to_s)

        investor = find_investor_by_email(email: email, message: 'Investor not found')
        return unless investor
        return unless require_active_investor!(investor, message: 'Investor is not active')

        fees = investor.trading_fees.order(applied_at: :desc).to_a
        approved_requests = approved_requests_for(investor)
        reversed_requests = reversed_requests_for(investor)
        strategy_operations_by_date = ::Public::StrategyOperationHistoryEnrichment.index_by_date_for(investor)
        visible_until = InvestorPublication.cutoff
        histories = serialized_histories(
          investor: investor,
          visible_until: visible_until,
          fees: fees,
          approved_requests: approved_requests,
          reversed_requests: reversed_requests,
          strategy_operations_by_date: strategy_operations_by_date
        )
        pending_requests = serialized_pending_requests(investor) + serialized_unpublished_approvals(investor, visible_until)

        render json: { data: sort_history_items(histories + pending_requests) }
      end

      private

      def approved_requests_for(investor)
        investor.investor_requests
                .where(status: 'APPROVED')
                .select(:id, :request_type, :method, :processed_at, :attachment_url)
                .to_a
      end

      def reversed_requests_for(investor)
        investor.investor_requests
                .where(status: 'REVERSED', request_type: 'DEPOSIT')
                .select(:id, :request_type, :method, :reversed_at, :amount)
                .to_a
      end

      # Los movimientos posteriores a las últimas 19:00 se publican en las próximas.
      def serialized_histories(investor:, visible_until:, fees:, approved_requests:, reversed_requests: [], strategy_operations_by_date: {})
        investor.portfolio_histories.where('date <= ?', visible_until).order(date: :desc).map do |history|
          PublicPortfolioHistoryItemSerializer.new(history, extra: history_extra_data(
            history: history,
            fees: fees,
            approved_requests: approved_requests,
            reversed_requests: reversed_requests,
            strategy_operations_by_date: strategy_operations_by_date
          )).as_json
        end
      end

      def serialized_pending_requests(investor)
        investor.investor_requests
                .where(status: ['PENDING', 'REJECTED', 'CANCELLED'])
                .order(requested_at: :desc)
                .map { |request| PublicPendingRequestHistoryItemSerializer.new(request).as_json }
      end

      # Solicitudes ya aprobadas cuyo movimiento se refleja en las próximas 19:00:
      # se muestran como aprobadas, con la hora en que impactan en el capital.
      def serialized_unpublished_approvals(investor, visible_until)
        investor.investor_requests
                .where(status: 'APPROVED')
                .where('processed_at > ?', visible_until)
                .order(processed_at: :desc)
                .map do |request|
                  PublicPendingRequestHistoryItemSerializer.new(request).as_json.merge(
                    date: request.processed_at,
                    reflectsAt: InvestorPublication.next_publication_at,
                  )
                end
      end

      def history_extra_data(history:, fees:, approved_requests:, reversed_requests: [], strategy_operations_by_date: {})
        extra = {}

        if %w[WITHDRAWAL DEPOSIT].include?(history.event)
          req = find_request_for_history(approved_requests, history)
          extra[:method] = req&.method
          extra[:attachmentUrl] = req&.attachment_url if history.event == 'DEPOSIT' && req&.attachment_url.present?
        end

        if history.event == 'DEPOSIT_REVERSAL'
          req = find_reversed_deposit_for_history(reversed_requests, history)
          extra[:method] = req&.method
        end

        if history.event == 'TRADING_FEE'
          fee = find_trading_fee_for_history(fees, history)
          if fee
            extra[:tradingFeePeriodLabel] = fee.source == 'WITHDRAWAL' ? 'Retiro' : period_label(fee)
            extra[:tradingFeePeriodStart] = fee.period_start
            extra[:tradingFeePeriodEnd] = fee.period_end
            extra[:tradingFeePercentage] = fee.fee_percentage.to_f
            extra[:tradingFeeSource] = fee.source
            extra[:tradingFeeWithdrawalAmount] = fee.withdrawal_amount.to_f if fee.source == 'WITHDRAWAL'
          end
        end

        if history.event == 'TRADING_FEE_ADJUSTMENT'
          fee = find_trading_fee_for_adjustment(fees, history)
          if fee
            extra[:tradingFeePeriodLabel] = period_label(fee)
            extra[:tradingFeePercentage] = fee.fee_percentage.to_f
          end
        end

        if history.event == 'OPERATING_RESULT'
          operation = strategy_operations_by_date[history.date.to_date]
          extra.merge!(::Public::StrategyOperationHistoryEnrichment.extra_fields(operation))
        end

        extra
      end

      def sort_history_items(items)
        items.sort_by do |item|
          d = item[:date]
          t = d.respond_to?(:to_time) ? d.to_time : Time.zone.parse(d.to_s)
          # Cuando retiro y comisión tienen la misma fecha, mostrar comisión primero (sort_key 0)
          # para que el Vpcust (saldo post-comisión) quede visualmente arriba del retiro.
          sort_key = (item[:event] == 'TRADING_FEE' && item[:tradingFeeSource] == 'WITHDRAWAL') ? 0 : 1
          [-t.to_f, sort_key]
        end
      end

      def period_label(fee)
        start_d = fee.period_start.to_date
        end_d = fee.period_end.to_date
        if start_d.month == end_d.month && start_d.year == end_d.year
          "#{end_d.year}-#{format('%02d', end_d.month)}"
        else
          q = ((end_d.month - 1) / 3) + 1
          "Q#{q} #{end_d.year}"
        end
      end

      def find_trading_fee_for_history(fees, history)
        ts = history.date.to_time
        amount_abs = history.amount.to_d.abs

        # Prefer matching by amount: PH.amount = -fee_amount, so fee_amount should match history.amount.abs
        # This avoids wrong matches when multiple fees exist in the same 10-min window (e.g. withdrawal + periodic)
        by_amount = fees.select do |f|
          (f.fee_amount.to_d - amount_abs).abs < BigDecimal('0.01') &&
            (f.applied_at.to_i - ts.to_i).abs <= 600
        end

        return by_amount.min_by { |f| (f.applied_at - ts).abs } if by_amount.any?

        # Fallback: timestamp only (legacy or rounding edge cases)
        fees.find { |f| (f.applied_at.to_i - ts.to_i).abs <= 600 }
      end

      def find_request_for_history(requests, history)
        ts = history.date.to_time.to_i
        requests.find { |r| r.request_type == history.event && (r.processed_at.to_i - ts).abs <= 600 }
      end

      def find_reversed_deposit_for_history(reversed_requests, history)
        ts = history.date.to_time.to_i
        reversed_requests.find do |r|
          (r.reversed_at.to_i - ts).abs <= 600 &&
            (BigDecimal(r.amount.to_s) - BigDecimal(history.amount.to_s)).abs < BigDecimal('0.01')
        end
      end

      def find_trading_fee_for_adjustment(fees, history)
        ts = history.date.to_time.to_i

        fees.find do |f|
          (f.updated_at.to_i - ts).abs <= 600 || (f.voided_at && (f.voided_at.to_i - ts).abs <= 600)
        end
      end

      def preview_pending_profit(investor, current_balance:)
        InvestorPendingProfit.pending_until(
          investor: investor,
          as_of: Time.current,
          current_balance: current_balance
        )
      end

      def format_name(name)
        name.to_s
          .downcase
          .split(' ')
          .map { |w| w[0] ? w[0].upcase + w[1..] : w }
          .join(' ')
      end
    end
  end
end
