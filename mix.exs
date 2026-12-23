defmodule EHLSTang25KRISCV.MixProject do
  use Mix.Project

  def project do
    [
      app: :ehls_tang25k_riscv,
      version: "0.4.0-dev",
      elixir: "~> 1.18",
      elixirc_paths: ["lib"],
      deps: deps(),
      description: "Elixir HLS's target for the Sipeed Tang Primer 25K: the SoC, AtomVM and the Mix tasks' work on it",
      package: [
        licenses: ["Apache-2.0"],
        links: %{"GitHub" => "https://github.com/elixir-hls/ehls_tang25k_riscv"},
        files: ~w(lib gateware blocks scripts board_gpio.json docs mix.exs README.md CHANGELOG.md LICENSE),
        exclude_patterns: [~r/__pycache__/, ~r/\.pyc$/]
      ]
    ]
  end

  def application, do: []

  # ELIXIR_HLS: a working copy of elixir-hls, with its ehls_atomvm (absolute: Mix takes a relative path from each
  # package's own directory)
  defp deps do
    path = System.get_env("ELIXIR_HLS")
    if path && Path.type(path) != :absolute, do: Mix.raise("ELIXIR_HLS=#{path}: give an absolute path")

    hls =
      if path,
        do: [{:elixir_hls, path: path}, {:ehls_atomvm, path: Path.join(path, "ehls_atomvm")}],
        else: [{:elixir_hls, "~> 0.4.0"}, {:ehls_atomvm, "~> 0.4.0"}]

    hls ++ [{:atomvm_tang25k, "~> 0.1"}]
  end
end
