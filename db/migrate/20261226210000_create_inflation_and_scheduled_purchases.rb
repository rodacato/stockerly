class CreateInflationAndScheduledPurchases < ActiveRecord::Migration[8.1]
  def change
    create_table :inflation_readings do |t|
      t.date :month, null: false, index: { unique: true }
      t.decimal :annual_rate, precision: 8, scale: 4, null: false
      t.timestamps
    end

    create_table :scheduled_purchases do |t|
      t.references :portfolio, null: false, foreign_key: true
      t.string :issuer, null: false
      t.decimal :amount, precision: 15, scale: 2, null: false
      t.integer :weekday, :month_day
      t.timestamps
      t.check_constraint "(weekday IS NULL) <> (month_day IS NULL)", name: "scheduled_purchases_one_rhythm"
    end

    create_table :scheduled_charges do |t|
      t.references :scheduled_purchase, null: false, foreign_key: true, index: false
      t.date :due_on, null: false
      t.boolean :happened, null: false, default: false
      t.timestamps
      t.index [ :scheduled_purchase_id, :due_on ], unique: true
    end
  end
end
