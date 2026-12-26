class AddSizeToDecisions < ActiveRecord::Migration[8.1]
  def change
    change_table :decisions, bulk: true do |t|
      t.string :part
      t.decimal :amount, precision: 15, scale: 2
    end
  end
end
