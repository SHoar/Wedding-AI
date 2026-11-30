require "json"
require "net/http"
require "uri"

class AiAgentClient
  class RequestError < StandardError; end

  DEFAULT_TIMEOUT = 90
  # Long enough for OpenAI quota fail-fast + Ollama summarize/RAG/answer (default gemma3:4b).
  RUNS_TIMEOUT = Integer(ENV.fetch("AI_RUNS_TIMEOUT", "300"))

  def initialize(base_url: ENV.fetch("AI_SERVICE_URL", "http://localhost:8000"), timeout: nil)
    @base_uri = URI(base_url)
    @timeout = timeout || ENV.fetch("AI_SERVICE_TIMEOUT", DEFAULT_TIMEOUT).to_i
  end

  def ask(question:, wedding:, guests:, tasks:, guestbook_entries:)
    payload = {
      question: question,
      wedding: wedding,
      guests: guests,
      tasks: tasks,
      guestbook_entries: guestbook_entries,
    }

    response = post_json("/ask", payload)

    answer = response["answer"]
    raise RequestError, "AI service returned an empty answer." if answer.blank?

    answer
  end

  def ask_docs(question:)
    response = post_json("/ask_docs", { question: question })

    answer = response["answer"]
    raise RequestError, "AI service returned an empty answer." if answer.blank?

    answer
  end

  def start_run(run_id:, wedding_id:, question:, auth_context:, wedding:, guests:, tasks:, guestbook_entries:)
    payload = {
      run_id: run_id,
      wedding_id: wedding_id,
      question: question,
      auth_context: auth_context,
      wedding: wedding,
      guests: guests,
      tasks: tasks,
      guestbook_entries: guestbook_entries,
    }

    response = post_json("/runs", payload, internal: true, read_timeout: RUNS_TIMEOUT)

    answer = response["answer"]
    raise RequestError, "AI service returned an empty answer." if answer.blank?

    answer
  end

  private

  attr_reader :base_uri, :timeout

  def post_json(path, payload, internal: false, read_timeout: nil)
    uri = base_uri.dup
    uri.path = path
    effective_timeout = read_timeout || timeout

    request = Net::HTTP::Post.new(uri)
    request["Content-Type"] = "application/json"
    request["Accept"] = "application/json"
    if internal
      token = ENV.fetch("AI_INTERNAL_TOKEN", "")
      raise RequestError, "AI_INTERNAL_TOKEN is not set." if token.blank?

      request["X-Internal-Token"] = token
    end
    request.body = JSON.generate(payload)

    response = Net::HTTP.start(
      uri.host,
      uri.port,
      use_ssl: uri.scheme == "https",
      open_timeout: [effective_timeout, 30].min,
      read_timeout: effective_timeout,
    ) { |http| http.request(request) }

    unless response.is_a?(Net::HTTPSuccess)
      raise RequestError, "AI service request failed (#{response.code}): #{response.body}"
    end

    JSON.parse(response.body)
  rescue JSON::ParserError => e
    raise RequestError, "AI service response was not valid JSON: #{e.message}"
  rescue StandardError => e
    raise RequestError, e.message
  end
end
