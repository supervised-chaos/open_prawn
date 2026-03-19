defmodule OpenPrawnWeb.PageController do
  use OpenPrawnWeb, :controller

  def home(conn, _params) do
    render(conn, :home)
  end
end
