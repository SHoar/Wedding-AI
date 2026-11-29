# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::AskJobs", type: :request do
  include ActiveJob::TestHelper

  let(:wedding) { create(:wedding) }
  let(:headers) { auth_headers(wedding_ids: [wedding.id]) }
  let(:base_path) { "/api/weddings/#{wedding.id}/ask_jobs" }

  describe "POST /api/weddings/:wedding_id/ask_jobs" do
    it "creates a run, enqueues a job, and returns 202" do
      expect {
        post base_path,
             params: { question: "How many guests?" },
             headers: headers,
             as: :json
      }.to change(AiAskRun, :count).by(1)
        .and have_enqueued_job(AiAskRunJob)

      expect(response).to have_http_status(:accepted)
      body = response.parsed_body
      expect(body).to include("run_id", "status")
      expect(body["status"]).to eq("queued")

      run = AiAskRun.last
      expect(run.question).to eq("How many guests?")
      expect(run.user_id).to eq("user-1")
      expect(run.wedding_id).to eq(wedding.id)
    end

    it "returns 422 when question is blank" do
      post base_path, params: { question: "   " }, headers: headers, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq({ "error" => "question required" })
    end

    it "returns 401 without JWT" do
      post base_path, params: { question: "x" }, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it "returns 403 for wedding not in token" do
      post base_path,
           params: { question: "x" },
           headers: auth_headers(wedding_ids: [0]),
           as: :json

      expect(response).to have_http_status(:forbidden)
    end

    it "returns 404 when wedding does not exist" do
      post "/api/weddings/0/ask_jobs",
           params: { question: "x" },
           headers: headers,
           as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "GET /api/weddings/:wedding_id/ask_jobs/:id" do
    let(:run) do
      create(:ai_ask_run, wedding: wedding, status: "completed", answer: "42 guests", user_id: "user-1")
    end

    it "returns run snapshot" do
      get "#{base_path}/#{run.id}", headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include(
        "run_id" => run.id,
        "status" => "completed",
        "answer" => "42 guests",
        "error" => nil,
      )
      expect(response.parsed_body["updated_at"]).to be_present
    end

    it "returns 401 without JWT" do
      get "#{base_path}/#{run.id}", as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it "returns 403 for wedding not in token" do
      get "#{base_path}/#{run.id}", headers: auth_headers(wedding_ids: [0]), as: :json

      expect(response).to have_http_status(:forbidden)
    end

    it "returns 404 when run does not belong to wedding" do
      other_wedding = create(:wedding)
      other_run = create(:ai_ask_run, wedding: other_wedding)

      get "#{base_path}/#{other_run.id}", headers: headers, as: :json

      expect(response).to have_http_status(:not_found)
    end
  end
end