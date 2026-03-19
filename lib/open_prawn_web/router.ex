defmodule OpenPrawnWeb.Router do
  use OpenPrawnWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {OpenPrawnWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/", OpenPrawnWeb do
    pipe_through :browser

    get "/", PageController, :home
    live "/chat", ChatLive
  end

  scope "/webhook", OpenPrawnWeb do
    pipe_through :api

    post "/line", WebhookController, :line
    post "/telegram", WebhookController, :telegram
    post "/slack", WebhookController, :slack
    post "/discord", WebhookController, :discord
    post "/whatsapp", WebhookController, :whatsapp
    get "/whatsapp", WebhookController, :whatsapp_verify
  end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:open_prawn, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: OpenPrawnWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end
end
