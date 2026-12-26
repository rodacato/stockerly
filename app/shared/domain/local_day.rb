# The owner's calendar day. The app runs in UTC, where a Mexican evening is already tomorrow.
module LocalDay
  ZONE = "America/Mexico_City".freeze

  module_function

  def today = Time.current.in_time_zone(ZONE).to_date
  def of(time) = time.in_time_zone(ZONE).to_date
end
