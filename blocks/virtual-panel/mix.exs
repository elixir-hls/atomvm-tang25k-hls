defmodule AtomVMTang25KVirtualPanel.MixProject do
  use Mix.Project

  def project do
    [
      app: :atomvm_tang25k_virtual_panel,
      version: "0.1.0",
      elixir: "~> 1.18",
      deps: [{:elixir_hls, "~> 0.1"}]
    ]
  end
end
