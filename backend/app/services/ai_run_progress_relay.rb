# frozen_string_literal: true

class AiRunProgressRelay
  CHANNEL_PATTERN = "ai_ask_run:*"

  def blocking_listen!
    redis = Redis.new(url: ENV.fetch("REDIS_URL"))
    redis.psubscribe(CHANNEL_PATTERN) do |on|
      on.pmessage do |_pattern, _channel, message|
        event = JSON.parse(message)
        run_id = event.fetch("run_id")
        ActionCable.server.broadcast("ai_ask_run_#{run_id}", event)
      end
    end
  end
end