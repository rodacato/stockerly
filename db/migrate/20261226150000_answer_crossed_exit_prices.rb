class AnswerCrossedExitPrices < ActiveRecord::Migration[8.1]
  def change
    add_column :exit_prices, :snoozed_until, :date
    change_table :decisions, bulk: true do |t|
      t.date :wait_until
      t.datetime :settled_at
      t.jsonb :released_exits, null: false, default: []
    end
  end
end
