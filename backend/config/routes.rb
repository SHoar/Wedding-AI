Rails.application.routes.draw do
  mount ActionCable.server => "/cable"

  get "/up", to: proc { [200, { "Content-Type" => "application/json" }, ['{"status":"ok"}']] }

  namespace :api do
    resources :weddings
    resources :guests
    resources :guestbook_entries
    resources :tasks

    post "/weddings/:wedding_id/ask_jobs", to: "ask_jobs#create"
    get "/weddings/:wedding_id/ask_jobs/:id", to: "ask_jobs#show"

    post "/weddings/:wedding_id/ask", to: "ask#create"
    get "/weddings/:wedding_id/ask/stream", to: "ask_stream#stream"
    get "/weddings/:wedding_id/guestbook_entries", to: "guestbook_entries#index"

    post "/dev/token", to: "dev_tokens#create"

    get "docs", to: "docs#index"
    get "docs/:filename", to: "docs#show", constraints: { filename: /[^\/]+/ }
  end
end
