defmodule EHLSHID.MixProject do
  use Mix.Project

  def project do
    [
      app: :ehls_hid,
      version: "0.1.0",
      elixir: "~> 1.18",
      deps: [{:elixir_hls, "~> 0.1"}]
    ]
  end
end
