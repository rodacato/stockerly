class CreateSavingsStatements < ActiveRecord::Migration[8.1]
  def change
    create_table :savings_statements do |t|
      t.references :portfolio, null: false, foreign_key: true
      t.string :provider, null: false
      t.date :period_start, null: false
      t.date :period_end, null: false
      t.decimal :opening_total, :closing_total, :cash, :deposited, :withdrawn, precision: 15, scale: 2, null: false
      t.jsonb :purchases, null: false, default: []
      t.timestamps
      t.index [ :portfolio_id, :provider, :period_end ], unique: true, name: "index_savings_statements_on_month"
    end

    create_table :savings_lots do |t|
      t.references :savings_statement, null: false, foreign_key: true
      t.string :issuer, :series, null: false
      t.date :matures_on
      t.decimal :titles, precision: 18, scale: 4, null: false
      t.decimal :price, precision: 18, scale: 8, null: false
      t.decimal :value, precision: 15, scale: 2, null: false
      t.decimal :rate, precision: 8, scale: 4, null: false
      t.timestamps
    end
  end
end
