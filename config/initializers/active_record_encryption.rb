# Generate values with: bin/rails db:encryption:init
placeholders = {
  primary_key: "dev-primary-key-not-for-production",
  deterministic_key: "dev-deterministic-key-not-for-prod",
  key_derivation_salt: "dev-key-derivation-salt-not-prod"
}
keys = placeholders.to_h { |name, _| [ name, ENV["ACTIVE_RECORD_ENCRYPTION_#{name.upcase}"].presence ] }
missing = keys.select { |_, value| value.nil? }.keys

# The placeholders are public, so data encrypted with them is readable by anyone who gets a copy.
# SECRET_KEY_BASE_DUMMY is the asset build, which encrypts nothing.
if missing.any? && Rails.env.production? && ENV["SECRET_KEY_BASE_DUMMY"].blank?
  names = missing.map { |name| "ACTIVE_RECORD_ENCRYPTION_#{name.upcase}" }.join(", ")
  raise "#{names} must be set in production. Generate values with: SECRET_KEY_BASE_DUMMY=1 bin/rails db:encryption:init"
end

keys.each do |name, value|
  Rails.application.config.active_record.encryption[name] = value || placeholders.fetch(name)
end
