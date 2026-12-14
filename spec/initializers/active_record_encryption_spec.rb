require "rails_helper"

RSpec.describe "Active Record Encryption keys" do
  names = %w[PRIMARY_KEY DETERMINISTIC_KEY KEY_DERIVATION_SALT].map { |name| "ACTIVE_RECORD_ENCRYPTION_#{name}" }
  settings = %i[primary_key deterministic_key key_derivation_salt]

  let(:encryption) { Rails.application.config.active_record.encryption }

  around do |example|
    env = ENV.to_h.slice(*names, "SECRET_KEY_BASE_DUMMY")
    before = settings.index_with { |name| encryption[name] }
    (names + [ "SECRET_KEY_BASE_DUMMY" ]).each { |name| ENV.delete(name) }
    example.run
  ensure
    (names + [ "SECRET_KEY_BASE_DUMMY" ]).each { |name| ENV[name] = env[name] }
    before.each { |name, value| encryption[name] = value }
  end

  def load_initializer(environment)
    allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new(environment))
    load Rails.root.join("config/initializers/active_record_encryption.rb")
  end

  it "refuses to boot production without any key, naming each one" do
    expect { load_initializer("production") }.to raise_error(RuntimeError) { |error|
      expect(error.message).to include(*names)
    }
  end

  it "refuses to boot production when Kamal ships one key as an empty string" do
    names.each { |name| ENV[name] = "a-real-value" }
    ENV[names.last] = ""

    expect { load_initializer("production") }.to raise_error(RuntimeError, /\A#{names.last} must be set/)
  end

  it "uses the configured keys in production" do
    names.each { |name| ENV[name] = "value-of-#{name}" }

    load_initializer("production")

    expect(settings.map { |name| encryption[name] }).to eq(names.map { |name| "value-of-#{name}" })
  end

  it "lets the asset build run without keys" do
    ENV["SECRET_KEY_BASE_DUMMY"] = "1"

    expect { load_initializer("production") }.not_to raise_error
  end

  it "falls back to placeholders in development" do
    load_initializer("development")

    expect(encryption.primary_key).to be_present
  end
end
