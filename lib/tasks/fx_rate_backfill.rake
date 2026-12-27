namespace :fx_rate_backfill do
  desc "Fill trades.fx_rate_at_execution (against MXN, at each trade's own date) where NULL"
  task trades: :environment do
    result = Trading::UseCases::FillMissingRates.call
    puts "fx_rate_backfill:trades — #{result[:filled].size} trade(s) updated, #{result[:skipped].size} skipped"
    result[:skipped].each { |trade| warn "  - trade=##{trade.id} #{trade.currency} on #{trade.executed_at.to_date}: skipped, no rate" }
  end
end
