require "rails_helper"
require "puma/configuration"

RSpec.describe "config/puma.rb" do
  around do |example|
    before = ENV["SOLID_QUEUE_IN_PUMA"]
    example.run
  ensure
    ENV["SOLID_QUEUE_IN_PUMA"] = before
  end

  def plugins_with(value)
    ENV["SOLID_QUEUE_IN_PUMA"] = value
    loaded = []
    config = Puma::Configuration.new(config_files: [ Rails.root.join("config/puma.rb").to_s ])
    allow(config).to receive(:load_plugin) { |name| loaded << name }
    config.load
    loaded
  end

  # Kamal ships every value as text, so the `false` in deploy.yml arrives as "false".
  [ nil, "", "false" ].each do |value|
    it "leaves the queue to its own process when SOLID_QUEUE_IN_PUMA is #{value.inspect}" do
      expect(plugins_with(value)).to eq([ :tmp_restart ])
    end
  end

  it "runs the queue inside Puma when SOLID_QUEUE_IN_PUMA is \"true\"" do
    expect(plugins_with("true")).to include(:solid_queue)
  end
end
