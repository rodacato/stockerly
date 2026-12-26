# What he said about one charge: only the provider knows, so it is asked.
class ScheduledCharge < ApplicationRecord
  belongs_to :scheduled_purchase

  validates :due_on, presence: true, uniqueness: { scope: :scheduled_purchase_id }
  validates :happened, inclusion: { in: [ true, false ] }
end
