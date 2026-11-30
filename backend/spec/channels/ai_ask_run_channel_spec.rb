# frozen_string_literal: true

require "rails_helper"

RSpec.describe AiAskRunChannel, type: :channel do
  let(:wedding) { create(:wedding) }
  let(:run) { create(:ai_ask_run, wedding: wedding) }

  context "when the run wedding is in the JWT" do
    before do
      stub_connection current_auth: { user_id: "user-1", wedding_ids: [wedding.id], roles: ["member"] }
    end

    it "subscribes and streams from the run channel" do
      subscribe run_id: run.id

      expect(subscription).to be_confirmed
      expect(subscription).to have_stream_from("ai_ask_run_#{run.id}")
    end

    it "receives broadcasts on the stream" do
      subscribe run_id: run.id

      payload = { "type" => "progress", "run_id" => run.id }
      expect do
        ActionCable.server.broadcast("ai_ask_run_#{run.id}", payload)
      end.to have_broadcasted_to("ai_ask_run_#{run.id}").with(payload)
    end
  end

  context "when the run wedding is not in the JWT" do
    before do
      stub_connection current_auth: { user_id: "user-1", wedding_ids: [wedding.id + 9_999], roles: ["member"] }
    end

    it "rejects the subscription" do
      subscribe run_id: run.id

      expect(subscription).to be_rejected
    end
  end
end