Rails.application.configure do
  ENV.fetch("FRONTEND_ORIGINS", "").split(",").each do |origin|
    host = origin.strip
    next if host.empty?

    begin
      parsed = URI(host.include?("://") ? host : "http://#{host}")
      config.hosts << parsed.host if parsed.host
    rescue URI::InvalidURIError
      config.hosts << host
    end
  end

  config.enable_reloading = true
  config.eager_load = false
  config.consider_all_requests_local = true
  config.server_timing = true
  config.action_controller.perform_caching = false
  config.cache_store = if ENV["REDIS_URL"].present?
    [:redis_cache_store, { url: ENV["REDIS_URL"] }]
  else
    :null_store
  end
  config.active_storage.service = :local if config.respond_to?(:active_storage)
  config.active_record.migration_error = :page_load
  config.active_record.verbose_query_logs = true
  config.log_level = :debug
  config.active_support.deprecation = :log

  config.active_job.queue_adapter = :sidekiq

  cable_origins = ENV.fetch("FRONTEND_ORIGINS", "").split(",").map(&:strip).reject(&:empty?)
  config.action_cable.allowed_request_origins = cable_origins if cable_origins.any?
end
