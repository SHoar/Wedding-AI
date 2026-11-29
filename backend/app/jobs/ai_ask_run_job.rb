# frozen_string_literal: true

class AiAskRunJob < ApplicationJob
  queue_as :ai_ask

  def perform(run_id)
    # Implemented in Task 8
  end
end