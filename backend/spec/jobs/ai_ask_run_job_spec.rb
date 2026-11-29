# frozen_string_literal: true

require "rails_helper"

RSpec.describe AiAskRunJob, type: :job do
  let(:base_url) { "http://ai-service.test" }
  let(:wedding) { create(:wedding) }
  let(:run) { create(:ai_ask_run, wedding: wedding, status: "queued", user_id: "user-1", question: "How many guests?") }

  around do |example|
    previous_url = ENV["AI_SERVICE_URL"]
    previous_token = ENV["AI_INTERNAL_TOKEN"]
    ENV["AI_SERVICE_URL"] = base_url
    ENV["AI_INTERNAL_TOKEN"] = "test-internal-token"
    example.run
  ensure
    ENV["AI_SERVICE_URL"] = previous_url
    ENV["AI_INTERNAL_TOKEN"] = previous_token
  end

  describe "#perform" do
    it "marks the run running then completed with the AI answer" do
      stub_request(:post, "#{base_url}/runs")
        .with(
          headers: { "X-Internal-Token" => "test-internal-token" },
          body: hash_including(
            "run_id" => run.id,
            "wedding_id" => wedding.id,
            "question" => "How many guests?",
            "auth_context" => { "user_id" => "user-1", "roles" => ["member"] },
            "wedding" => hash_including("id" => wedding.id)
          )
        )
        .to_return(
          status: 200,
          body: { answer: "You have 0 guests." }.to_json,
          headers: { "Content-Type" => "application/json" }
        )

      expect { described_class.perform_now(run.id) }
        .to change { run.reload.status }.from("queued").to("completed")

      expect(run.answer).to eq("You have 0 guests.")
      expect(run.error_message).to be_nil
      expect(run.heartbeat_at).to be_present
    end

    it "marks the run failed when the AI service returns an error" do
      stub_request(:post, "#{base_url}/runs")
        .to_return(status: 502, body: "Bad Gateway")

      expect { described_class.perform_now(run.id) }.not_to raise_error

      run.reload
      expect(run.status).to eq("failed")
      expect(run.error_message).to match(/502/)
      expect(run.answer).to be_nil
    end

    it "marks the run failed and re-raises on unexpected errors" do
      allow(AskContextBuilder).to receive(:build).and_raise(RuntimeError, "unexpected failure")

      expect { described_class.perform_now(run.id) }
        .to raise_error(RuntimeError, "unexpected failure")

      run.reload
      expect(run.status).to eq("failed")
      expect(run.error_message).to eq("unexpected failure")
      expect(run.answer).to be_nil
    end
  end
end