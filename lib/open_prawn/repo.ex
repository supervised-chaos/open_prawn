defmodule OpenPrawn.Repo do
  use Ecto.Repo,
    otp_app: :open_prawn,
    adapter: Ecto.Adapters.SQLite3
end
