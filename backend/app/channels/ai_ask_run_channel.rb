# frozen_string_literal: true

class AiAskRunChannel < ApplicationCable::Channel
  def subscribed
    run = AiAskRun.find(params[:run_id])
    unless current_auth[:wedding_ids].include?(run.wedding_id)
      reject
      return
    end

    stream_from "ai_ask_run_#{run.id}"
  end
end