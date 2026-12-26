module Settings
  class BackupsController < AuthenticatedController
    rate_limit to: 5, within: 1.minute, only: :create

    def show; end

    def create
      return refuse unless current_user.authenticate(params[:password].to_s)

      response.headers["Cache-Control"] = "no-store"
      backup = Trading::Queries::Backup.new(current_user)
      if params[:file] == "trades"
        send_data backup.trades_csv, filename: "stockerly-compras-#{Date.current}.csv", type: "text/csv"
      else
        send_data JSON.pretty_generate(backup.to_h.as_json), filename: "stockerly-respaldo-#{Date.current}.json", type: "application/json"
      end
    end

    private

    def refuse
      @wrong = true
      render :show, status: :unprocessable_content
    end
  end
end
