# frozen_string_literal: true

module Api
  module Public
    class MonthlyReportPdfsController < BaseController
      def show
        investor = resolve_investor(email: email_from_path)
        return unless investor

        month = parse_month_param
        return if performed?

        report = InvestorMonthlyReportPdf.published.find_by(investor_id: investor.id, month: month)
        unless report
          render json: { error: 'Reporte no encontrado' }, status: :not_found
          return
        end

        send_data report.pdf_data,
                  type: 'application/pdf',
                  disposition: 'attachment',
                  filename: report.download_filename
      end

      private

      def parse_month_param
        raw = params[:month].presence || InvestorMonthlyReportPdf.last_closed_month
        parsed = InvestorMonthlyReportPdfs::Month.parse(raw)
        return parsed if parsed

        render_error('Mes inválido. Usar formato YYYY-MM', status: :unprocessable_content)
        nil
      end
    end
  end
end
