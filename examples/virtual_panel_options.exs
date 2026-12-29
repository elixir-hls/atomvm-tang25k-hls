options =
  case System.argv() do
    ["grid"] ->
      [columns: 8, rows: 3, initial: 1]

    ["parts"] ->
      [
        parts: [
          digit: [kind: :seven_seg, cell: {4, 1}, label: "MODE"],
          pressed_led: [kind: :led, cell: {2, 1}, label: "PRESSED"],
          mode_led: [kind: :led, cell: {7, 1}, label: "ENABLED"],
          push: [kind: :push, cell: {2, 4}, label: "PUSH"],
          mode: [kind: :slide, cell: {7, 4}, label: "SLIDE"]
        ]
      ]
  end

IO.write(Base.encode64(:erlang.term_to_binary([{EHLS.VirtualPanel, options}])))
