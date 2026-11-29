# frozen_string_literal: true

module Api
  class AskJobsController < BaseController
    include Authenticatable

    before_action :authenticate_jwt!
    before_action :set_wedding
    before_action -> { assert_wedding_access!(@wedding.id) }

    def create
      question = params.fetch(:question, "").to_s.strip
      if question.blank?
        return render(json: { error: "question required" }, status: :unprocessable_entity)
      end

      run = @wedding.ai_ask_runs.create!(
        user_id: current_auth[:user_id],
        question: question,
        status: "queued"
      )
      AiAskRunJob.perform_later(run.id)
      render json: { run_id: run.id, status: run.status }, status: :accepted
    end

    def show
      run = @wedding.ai_ask_runs.find(params[:id])
      render json: {
        run_id: run.id,
        status: run.status,
        answer: run.answer,
        error: run.error_message,
        updated_at: run.updated_at
      }
    end

    private

    def set_wedding
      @wedding = Wedding.find(params[:wedding_id])
    end
  end
end