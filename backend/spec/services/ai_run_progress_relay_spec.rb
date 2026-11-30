# frozen_string_literal: true

require "rails_helper"

RSpec.describe AiRunProgressRelay do
  describe "#blocking_listen!" do
    it "broadcasts parsed Redis pub/sub messages to ActionCable" do
      ENV["REDIS_URL"] ||= "redis://localhost:6379/0"
      pmessage_handler = nil
      redis = instance_double(Redis)
      allow(Redis).to receive(:new).and_return(redis)
      allow(redis).to receive(:psubscribe) do |pattern, &block|
        expect(pattern).to eq(described_class::CHANNEL_PATTERN)
        on = Object.new
        on.define_singleton_method(:pmessage) { |&handler| pmessage_handler = handler }
        block.call(on)
      end

      listener = Thread.new { described_class.new.blocking_listen! }
      sleep 0.05 until pmessage_handler

      payload = { "run_id" => 42, "type" => "progress", "message" => "Summarizing" }
      expect do
        pmessage_handler.call("ai_ask_run:*", "ai_ask_run:42", payload.to_json)
      end.to have_broadcasted_to("ai_ask_run_42").with(payload)

      listener.kill
    end
  end
end