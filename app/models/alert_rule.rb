# Nothing writes or evaluates rules any more (ADR-033). The rows stay, and old notices point to them.
class AlertRule < ApplicationRecord
  belongs_to :user
  has_many :alert_events, dependent: :nullify
end
