# frozen_string_literal: true

class AiAskRunJob < ApplicationJob
  queue_as :ai_ask

  def perform(run_id)
    run = AiAskRun.find(run_id)
    run.update!(status: "running", heartbeat_at: Time.current)

    context = AskContextBuilder.build(run.wedding)
    auth_context = { user_id: run.user_id, roles: ["member"] }
    client = AiAgentClient.new

    answer = client.start_run(
      run_id: run.id,
      wedding_id: run.wedding_id,
      question: run.question,
      auth_context: auth_context,
      **context
    )

    run.update!(
      status: "completed",
      answer: answer,
      error_message: nil,
      heartbeat_at: Time.current
    )
  rescue AiAgentClient::RequestError => e
    run&.update!(
      status: "failed",
      error_message: e.message,
      heartbeat_at: Time.current
    )
  rescue StandardError => e
    run&.update!(
      status: "failed",
      error_message: e.message,
      heartbeat_at: Time.current
    )
    raise
  end
end