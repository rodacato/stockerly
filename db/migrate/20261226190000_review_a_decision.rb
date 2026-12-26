class ReviewADecision < ActiveRecord::Migration[8.1]
  def change
    add_column :decisions, :reviewed_at, :datetime
  end
end
