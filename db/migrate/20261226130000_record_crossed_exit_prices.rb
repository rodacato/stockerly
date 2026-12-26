class RecordCrossedExitPrices < ActiveRecord::Migration[8.1]
  def change
    change_table :exit_prices, bulk: true do |t|
      t.datetime :crossed_at
      t.decimal :crossed_price, precision: 15, scale: 4
    end
    add_column :notifications, :path, :string
  end
end
