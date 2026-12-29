module Requests
  class Approve
    def initialize(request_id:, processed_at: nil, approved_by: nil)
      @request_id = request_id
      @processed_at_override = processed_at
      @approved_by = approved_by
    end

    def call
      req = InvestorRequest.includes(investor: :portfolio).find_by(id: @request_id)
      raise StandardError, 'Solicitud no encontrada' unless req
      raise StandardError, 'Solo se pueden aprobar solicitudes pendientes' unless req.status == 'PENDING'

      portfolio = req.investor.portfolio || Portfolio.create!(investor: req.investor)

      processed_at = normalize_processed_at(@processed_at_override) || Time.current

      requested_amount = BigDecimal(req.amount.to_s)

      has_future_history =
        PortfolioHistory.where(investor_id: req.investor_id, status: 'COMPLETED')
                        .where('date > ?', processed_at)
                        .exists?

      withdrawal_fee = nil
      balance_after = nil

      ActiveRecord::Base.transaction do
        # Bloqueo y re-chequeo: el inversor puede haberla cancelado mientras tanto.
        req.lock!
        raise StandardError, 'Solo se pueden aprobar solicitudes pendientes' unless req.status == 'PENDING'
        WithdrawalsPause.ensure_inactive! if req.request_type == 'WITHDRAWAL'

        req.update!(status: 'APPROVED', processed_at: processed_at)
        OperationNumber.assign!(req)

        if has_future_history
          # Backfilling: compute balance at processed_at and rebuild snapshot from history.
          last = PortfolioHistory.where(investor_id: req.investor_id, status: 'COMPLETED')
                                 .where('date <= ?', processed_at)
                                 .order(date: :desc, created_at: :desc)
                                 .first

          previous_balance = BigDecimal((last ? last.new_balance : portfolio.current_balance).to_s)
          new_balance = if req.request_type == 'DEPOSIT'
            previous_balance + requested_amount
          else
            raise StandardError, 'Balance insuficiente para realizar el retiro' if previous_balance < requested_amount

            withdrawal_fee = calculate_and_apply_withdrawal_fee(
              request: req,
              previous_balance: previous_balance,
              requested_amount: requested_amount,
              processed_at: processed_at
            )

            previous_balance - requested_amount - withdrawal_fee[:fee_amount]
          end
          balance_after = new_balance

          if req.request_type == 'DEPOSIT'
            PortfolioHistory.create!(
              investor_id: req.investor_id,
              operation_number: req.operation_number,
              event: req.request_type,
              amount: requested_amount,
              previous_balance: previous_balance,
              new_balance: new_balance,
              status: 'COMPLETED',
              date: processed_at
            )
          else
            create_withdrawal_histories!(
              request: req,
              previous_balance: previous_balance,
              processed_at: processed_at,
              requested_amount: requested_amount,
              fee_amount: withdrawal_fee[:fee_amount]
            )
          end

          PortfolioRecalculator.recalculate!(req.investor)
        else
          # Normal case: apply incrementally using current portfolio snapshot.
          previous_balance = BigDecimal(portfolio.current_balance.to_s)
          new_balance = if req.request_type == 'DEPOSIT'
            previous_balance + requested_amount
          else
            raise StandardError, 'Balance insuficiente para realizar el retiro' if previous_balance < requested_amount

            withdrawal_fee = calculate_and_apply_withdrawal_fee(
              request: req,
              previous_balance: previous_balance,
              requested_amount: requested_amount,
              processed_at: processed_at
            )

            fee_amount = withdrawal_fee[:fee_amount]
            previous_balance - requested_amount - fee_amount
          end
          balance_after = new_balance

          if req.request_type == 'DEPOSIT'
            PortfolioHistory.create!(
              investor_id: req.investor_id,
              operation_number: req.operation_number,
              event: req.request_type,
              amount: requested_amount,
              previous_balance: previous_balance,
              new_balance: new_balance,
              status: 'COMPLETED',
              date: processed_at
            )
          else
            create_withdrawal_histories!(
              request: req,
              previous_balance: previous_balance,
              processed_at: processed_at,
              requested_amount: requested_amount,
              fee_amount: fee_amount
            )
          end

          # total_invested = ingresos acumulados (depósitos + referidos − reversos); retiros no lo modifican.
          new_total_invested =
            if req.request_type == 'DEPOSIT'
              BigDecimal(portfolio.total_invested.to_s) + requested_amount
            else
              BigDecimal(portfolio.total_invested.to_s)
            end

          portfolio.update!(
            current_balance: new_balance.to_f,
            total_invested: new_total_invested.to_f,
          )
        end
      end

      # Send approval email notification
      begin
        if req.request_type == 'DEPOSIT'
          OutgoingEmails::Draft.call(kind: 'DEPOSIT_APPROVED', investor: req.investor, request: req)
          AdminMailer.deposit_approved_notification(req).deliver_later
        elsif req.request_type == 'WITHDRAWAL'
          OutgoingEmails::Draft.call(
            kind: 'WITHDRAWAL_APPROVED', investor: req.investor, request: req, withdrawal_fee: withdrawal_fee
          )
          AdminMailer.withdrawal_approved_notification(req, withdrawal_fee).deliver_later
        end
      rescue => e
        Rails.logger.error("Failed to send approval email: #{e.message}")
        # Continue even if email fails
      end

      # Aviso al celular del inversor (si activó los avisos en la app).
      PushNotifications::RequestProcessed.call(request: req, outcome: 'APPROVED')

      enqueue_receipt(req, balance_after)

      true
    end

    private

    def enqueue_receipt(req, balance_after)
      RequestReceiptPdfs::GenerateJob.perform_later(request_id: req.id, balance_after: balance_after.to_s)
    rescue StandardError => e
      Rails.logger.error("Failed to enqueue receipt PDF for request #{req.id}: #{e.message}")
    end

    # Accepts:
    # - nil
    # - "YYYY-MM-DD" (interpreted as 19:00 local time to preserve ordering after daily operating at 17:00)
    # - ISO datetime string
    # - Time
    def normalize_processed_at(value)
      return value.in_time_zone if value.is_a?(Time)
      return nil if value.blank?

      s = value.to_s.strip
      return nil if s.empty?

      if s.match?(/\A\d{4}-\d{2}-\d{2}\z/)
        d = Date.parse(s)
        return Time.zone.local(d.year, d.month, d.day, 19, 0, 0)
      end

      Time.zone.parse(s)
    rescue StandardError
      nil
    end

    def calculate_and_apply_withdrawal_fee(request:, previous_balance:, requested_amount:, processed_at:)
      pending_profit = InvestorPendingProfit.pending_until(
        investor: request.investor,
        as_of: processed_at,
        current_balance: previous_balance
      )
      fee_amount = BigDecimal('0')
      realized_profit = BigDecimal('0')
      percentage = BigDecimal(request.investor.trading_fee_percentage.to_s)

      if pending_profit.positive?
        raise StandardError, 'Usuario aprobador inválido para aplicar trading fee por retiro' if @approved_by.blank?

        # Fee is charged on the full accumulated profit (not proportional to withdrawal amount).
        # The investor always receives the full requested amount; fee is an additional deduction.
        realized_profit = pending_profit
        fee_amount = (realized_profit * (percentage / 100)).round(2, :half_up)
      end

      if requested_amount + fee_amount > previous_balance
        raise StandardError, 'Balance insuficiente: el retiro más la comisión supera el saldo disponible'
      end

      trading_fee = nil
      if fee_amount.positive?
        trading_fee = TradingFee.create!(
          investor: request.investor,
          applied_by: @approved_by,
          period_start: processed_at.to_date,
          period_end: processed_at.to_date + 1.day,
          profit_amount: realized_profit,
          fee_percentage: percentage,
          fee_amount: fee_amount,
          source: 'WITHDRAWAL',
          withdrawal_amount: requested_amount,
          withdrawal_request_id: request.id,
          notes: "Trading Fee por retiro (request ##{request.id})",
          applied_at: processed_at
        )
      end

      {
        fee_amount: fee_amount,
        realized_profit: realized_profit,
        fee_percentage: percentage,
        pending_profit: pending_profit,
        requested_amount: requested_amount,
        trading_fee_id: trading_fee&.id
      }
    end

    def create_withdrawal_histories!(request:, previous_balance:, processed_at:, requested_amount:, fee_amount:)
      withdrawal_new_balance = previous_balance - requested_amount
      PortfolioHistory.create!(
        investor_id: request.investor_id,
        operation_number: request.operation_number,
        event: 'WITHDRAWAL',
        amount: requested_amount,
        previous_balance: previous_balance,
        new_balance: withdrawal_new_balance,
        status: 'COMPLETED',
        date: processed_at
      )

      return if fee_amount <= 0

      PortfolioHistory.create!(
        investor_id: request.investor_id,
        operation_number: request.operation_number,
        event: 'TRADING_FEE',
        amount: -fee_amount,
        previous_balance: withdrawal_new_balance,
        new_balance: withdrawal_new_balance - fee_amount,
        status: 'COMPLETED',
        date: processed_at
      )
    end
  end
end
