class AClosedPositionKeepsItsExits < ActiveRecord::Migration[8.1]
  def change
    add_column :positions, :ended_exits, :jsonb, null: false, default: []
  end
end
