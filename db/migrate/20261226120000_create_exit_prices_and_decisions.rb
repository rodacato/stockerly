class CreateExitPricesAndDecisions < ActiveRecord::Migration[8.1]
  def change
    create_table :exit_prices do |t|
      t.references :portfolio, null: false, foreign_key: true
      t.references :asset, null: false, foreign_key: true
      t.string :side, null: false
      t.decimal :price, precision: 15, scale: 4, null: false
      t.datetime :set_at, null: false
      t.timestamps
    end
    add_index :exit_prices, %i[portfolio_id asset_id side], unique: true
    add_check_constraint :exit_prices, "price > 0", name: "exit_prices_price_positive"

    create_table :decisions do |t|
      t.references :portfolio, null: false, foreign_key: true
      t.references :asset, null: false, foreign_key: true
      t.references :replaces, foreign_key: { to_table: :decisions, on_delete: :nullify }
      t.string :kind, null: false
      t.text :reason
      t.text :exit_note
      t.string :exit_side
      t.decimal :exit_price, precision: 15, scale: 4
      t.decimal :price, precision: 15, scale: 4
      t.timestamps
    end
    add_index :decisions, %i[portfolio_id asset_id created_at]
  end
end
