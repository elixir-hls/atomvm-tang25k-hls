defmodule EHLS.VirtualPanel.Circuits do
  @moduledoc false
  use EHLS, blocks: [EHLS.VirtualPanel]
  alias EHLS.VirtualPanel.Art
  require EHLS.VirtualPanel.LayoutCircuits

  @options EHLS.VirtualPanel.circuit_options(__ENV__)
  @windows Art.windows(@options)
  @last_slot length(@windows) - 1
  @geometry (for {x, y, w, h, _} <- @windows do
               x ||| (x + w - 1) <<< 9 ||| y <<< 18 ||| (y + h - 1) <<< 27
             end)
  @sprite_info for {_, _, w, h, style} <- @windows, do: w * h ||| style <<< 12
  # Run-length art words hold {run - 1 :: u16, RGB565 :: u16}.
  {art, [0 | starts]} = Art.build(@options)
  @art art
  @sprite_starts starts
  @rom_mask (1 <<< length(Integer.digits(length(@art) - 1, 2))) - 1

  @frequency System.get_env("EHLS_PANEL_SYS_CLK_HZ", "50000000") |> String.to_integer()
  @ticks_per_ms div(@frequency, 1000)
  @lcd_divider_reload max(1, div(@frequency + 24_999_999, 25_000_000)) - 1
  @touch_divider_reload max(1, div(@frequency + 2_999_999, 3_000_000)) - 1
  @poll_reload max(1, div(@frequency, 200)) - 1
  @spi_gap_reload 31

  # Each entry packs a two-bit operation (command, data, wait or end) and one byte.
  @lcd_init [
              0x001,
              0x200,
              0x011,
              0x200,
              0x03A,
              0x155,
              0x036,
              0x128,
              0x0C2,
              0x144,
              0x0C5,
              0x100,
              0x100,
              0x100,
              0x100,
              0x0E0,
              0x10F,
              0x11F,
              0x11C,
              0x10C,
              0x10F,
              0x108,
              0x148,
              0x198,
              0x137,
              0x10A,
              0x113,
              0x104,
              0x111,
              0x10D,
              0x100,
              0x0E1,
              0x10F,
              0x132,
              0x12E,
              0x10B,
              0x10D,
              0x105,
              0x147,
              0x175,
              0x137,
              0x106,
              0x110,
              0x103,
              0x124,
              0x120,
              0x100,
              0x0E2,
              0x10F,
              0x132,
              0x12E,
              0x10B,
              0x10D,
              0x105,
              0x147,
              0x175,
              0x137,
              0x106,
              0x110,
              0x103,
              0x124,
              0x120,
              0x100,
              0x029
            ] ++ List.duplicate(0x300, 64)
  @reset_delay 50 * @ticks_per_ms - 1
  @wake_delay 150 * @ticks_per_ms - 1

  @phase_reset_wait 0
  @phase_wake_wait 1
  @phase_init 2
  @phase_init_wait 3
  @phase_setup 4
  @phase_window 5
  @phase_rom_wait 6
  @phase_run 7
  @phase_pixel 8
  @phase_pixel_done 9
  @phase_idle 10
  @phase_start_spi 11
  @phase_wait_spi 12
  @phase_gap_wait 13
  @phase_reset_start 14

  defhls window_byte(index :: u4, geometry :: u42) :: u8 do
    x_start = geometry &&& 0x1FF
    x_end = geometry >>> 9 &&& 0x1FF
    y_start = geometry >>> 18 &&& 0x1FF
    y_end = geometry >>> 27

    cond do
      index == 0 -> 0x2A
      index == 1 -> x_start >>> 8
      index == 2 -> x_start
      index == 3 -> x_end >>> 8
      index == 4 -> x_end
      index == 5 -> 0x2B
      index == 6 -> y_start >>> 8
      index == 7 -> y_start
      index == 8 -> y_end >>> 8
      index == 9 -> y_end
      true -> 0x2C
    end
  end

  defhls render_step(
           {busy_bit, pause_bit, level, drawn} :: {u1, u1, u1, u1},
           {phase, resume, delay, init_index, window_index, background, booting, turn_on,
            boot_slot, window_slot, scan_slot, pixels, address, run, color, gap, pair,
            first_pending, first_pixel, word, cs, dc, reset_n} ::
             {u4, u4, u32, u7, u4, u1, u1, u1, u8, u8, u8, u18, u32, u16, u16, u16, u1, u1, u16,
              u32, u1, u1, u1}
         ) ::
           {{u1, u8, u8, u1, u1, u32, u1, u1, u1, u1, u1},
            {u4, u4, u32, u7, u4, u1, u1, u1, u8, u8, u8, u18, u32, u16, u16, u16, u1, u1, u16,
             u32, u1, u1, u1}} do
    busy = busy_bit == 1
    pause = pause_bit == 1
    slot_on = if booting == 1, do: 0, else: level
    changed = level != drawn
    boot_last = boot_slot == @last_slot
    scan_last = scan_slot == @last_slot
    slot = if booting == 1, do: boot_slot, else: scan_slot
    sprite = Enum.at(@sprite_info, slot)
    sprite_index = (sprite >>> 12) <<< 1 ||| slot_on
    sprite_start = Enum.at(@sprite_starts, sprite_index)
    gap_reload = @spi_gap_reload
    init_entry = Enum.at(@lcd_init, init_index)
    kind = init_entry >>> 8 &&& 3
    init_send = phase == @phase_init and kind < 2
    window_send = phase == @phase_window
    pixel_send = phase == @phase_pixel and first_pending == 1
    send = init_send or window_send or pixel_send
    first_done = phase == @phase_pixel_done and pixels == 1
    more_pixels = phase == @phase_pixel_done and pixels != 1
    draw_done = first_done and background == 0 and booting == 0
    begin_spi = phase == @phase_gap_wait and gap == 0
    art = Enum.at(@art, address)

    next_phase =
      cond do
        send ->
          @phase_gap_wait

        phase == @phase_reset_start ->
          @phase_reset_wait

        phase == @phase_reset_wait ->
          if delay == 0, do: @phase_wake_wait, else: phase

        phase == @phase_wake_wait or phase == @phase_init_wait ->
          if delay == 0, do: @phase_init, else: phase

        phase == @phase_init ->
          if kind == 2, do: @phase_init_wait, else: @phase_setup

        phase == @phase_setup ->
          @phase_window

        phase == @phase_rom_wait ->
          @phase_run

        phase == @phase_run ->
          @phase_pixel

        phase == @phase_pixel ->
          @phase_pixel_done

        first_done ->
          if background == 1 or (booting == 1 and not boot_last),
            do: @phase_setup,
            else: @phase_idle

        more_pixels ->
          if run == 0, do: @phase_rom_wait, else: @phase_pixel

        phase == @phase_idle ->
          if not pause and changed, do: @phase_setup, else: phase

        phase == @phase_gap_wait ->
          if begin_spi, do: @phase_start_spi, else: phase

        phase == @phase_start_spi ->
          @phase_wait_spi

        phase == @phase_wait_spi ->
          if busy, do: phase, else: resume

        true ->
          @phase_reset_wait
      end

    next_delay =
      cond do
        phase == @phase_reset_start ->
          @reset_delay

        phase == @phase_reset_wait and delay == 0 ->
          @wake_delay

        phase == @phase_init and kind == 2 ->
          @wake_delay

        (phase == @phase_reset_wait or phase == @phase_wake_wait or phase == @phase_init_wait) and
            delay != 0 ->
          delay - 1

        true ->
          delay
      end

    next_address =
      cond do
        phase == @phase_setup -> if background == 1, do: 0, else: sprite_start &&& @rom_mask
        more_pixels and run == 0 -> address + 1 &&& @rom_mask
        true -> address
      end

    next_pixels =
      cond do
        phase == @phase_setup -> if background == 1, do: 153_600, else: sprite &&& 0xFFF
        more_pixels -> pixels - 1
        true -> pixels
      end

    next_run =
      cond do
        phase == @phase_run -> art >>> 16
        more_pixels and run != 0 -> run - 1
        true -> run
      end

    next_cs =
      cond do
        begin_spi -> 0
        first_done or (phase == @phase_init and kind == 3) -> 1
        phase == @phase_wait_spi and not busy and pair == 0 -> 1
        true -> cs
      end

    {next_dc, next_pair, next_word, next_resume} =
      cond do
        init_send ->
          {kind, 0, init_entry &&& 0xFF, @phase_init}

        window_send ->
          is_data =
            if window_index == 0 or window_index == 5 or window_index == 10, do: 0, else: 1

          bounds =
            if background == 1,
              do: 479 <<< 9 ||| 319 <<< 27,
              else: Enum.at(@geometry, window_slot)

          {is_data, 0, window_byte(window_index, bounds),
           if(window_index == 10, do: @phase_run, else: @phase_window)}

        pixel_send ->
          {1, 1, first_pixel <<< 16 ||| color, @phase_pixel_done}

        true ->
          {dc, pair, word, resume}
      end

    next_gap =
      if send,
        do: gap_reload,
        else: if(phase == @phase_gap_wait and gap != 0, do: gap - 1, else: gap)

    next_init = if phase == @phase_init, do: init_index + 1, else: init_index

    next_window =
      if phase == @phase_setup,
        do: 0,
        else: if(phase == @phase_window, do: window_index + 1, else: window_index)

    next_background = if first_done, do: 0, else: background
    next_booting = if first_done and background == 0 and boot_last, do: 0, else: booting
    next_on = if phase == @phase_setup, do: slot_on, else: turn_on

    next_boot_slot =
      if first_done and background == 0 and booting == 1 and not boot_last,
        do: boot_slot + 1,
        else: boot_slot

    next_window_slot =
      if phase == @phase_setup,
        do: if(booting == 1, do: boot_slot, else: scan_slot),
        else: window_slot

    advance_scan =
      (phase == @phase_setup and booting == 0) or
        (phase == @phase_idle and not pause and not changed)

    next_scan = if advance_scan, do: if(scan_last, do: 0, else: scan_slot + 1), else: scan_slot
    next_color = if phase == @phase_run, do: art &&& 0xFFFF, else: color

    next_pending =
      if phase == @phase_setup,
        do: 0,
        else: if(phase == @phase_pixel, do: 1 - first_pending, else: first_pending)

    next_first = if phase == @phase_pixel and first_pending == 0, do: color, else: first_pixel

    next_reset =
      if phase == @phase_reset_start,
        do: 0,
        else: if(phase == @phase_reset_wait and delay == 0, do: 1, else: reset_n)

    start = if begin_spi, do: 1, else: 0
    mark_drawn = if draw_done, do: 1, else: 0

    idle = if next_phase == @phase_idle, do: 1, else: 0

    {{next_on, next_window_slot, next_scan, start, next_pair, next_word, next_cs, next_dc,
      next_reset, mark_drawn, idle},
     {next_phase, next_resume, next_delay, next_init, next_window, next_background, next_booting,
      next_on, next_boot_slot, next_window_slot, next_scan, next_pixels, next_address, next_run,
      next_color, next_gap, next_pair, next_pending, next_first, next_word, next_cs, next_dc,
      next_reset}}
  end

  # Match a just-completed window immediately, then remember it across scans.
  # Four banks cover up to 32 seven-segment parts (256 individual windows).
  defhls track_drawn(
           {scan, window, mark, on} :: {u8, u8, u1, u1},
           {bank0, bank1, bank2, bank3} :: {u64, u64, u64, u64}
         ) ::
           {u1, {u64, u64, u64, u64}} do
    scan_bank = scan >>> 6

    old =
      cond do
        scan_bank == 0 -> bank0
        scan_bank == 1 -> bank1
        scan_bank == 2 -> bank2
        true -> bank3
      end

    drawn = if mark == 1 and scan == window, do: on, else: old >>> (scan &&& 63) &&& 1

    window_bank = window >>> 6
    bit = 0x8000000000000000 >>> unsigned(63 - (window &&& 63), 6)
    value = if on == 1, do: bit, else: 0
    keep = bxor(bit, 0xFFFFFFFFFFFFFFFF)
    next0 = if mark == 1 and window_bank == 0, do: (bank0 &&& keep) ||| value, else: bank0
    next1 = if mark == 1 and window_bank == 1, do: (bank1 &&& keep) ||| value, else: bank1
    next2 = if mark == 1 and window_bank == 2, do: (bank2 &&& keep) ||| value, else: bank2
    next3 = if mark == 1 and window_bank == 3, do: (bank3 &&& keep) ||| value, else: bank3

    {drawn, {next0, next1, next2, next3}}
  end

  definstance drawn_windows, on: :fpga do
    {input(:vp_scan), input(:vp_window), input(:vp_mark), input(:vp_on)}
    |> to_clocked(:sys)
    |> transform(0, &track_drawn/2, output: :comb)
    |> output(:vp_drawn)
  end

  definstance renderer, on: :fpga do
    {input(:vp_busy), input(:vp_request), input(:vp_level), input(:vp_drawn)}
    |> to_clocked(:sys)
    |> transform(
      {14, 0, 0, 0, 0, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 1},
      &render_step/2,
      rom: [:art],
      initial: {0, 0, 0, 0, 0, 0, 1, 0, 1, 0, 0}
    )
    |> output([
      :vp_on,
      :vp_window,
      :vp_scan,
      :vp_start,
      :vp_pair,
      :vp_word,
      :vp_lcd_cs,
      :vp_dc,
      :vp_reset,
      :vp_mark,
      :vp_idle
    ])
  end

  # Counter and shift state are kept separately from the registered pin outputs.
  defhls spi_step(
           {start, pair, word} :: {u1, u1, u32},
           {busy, sclk, mosi, shift, remaining, divider} ::
             {u1, u1, u1, u32, u5, u16}
         ) :: {{u1, u1, u1}, {u1, u1, u1, u32, u5, u16}} do
    reload = @lcd_divider_reload

    {busy, sclk, mosi, shift, remaining, divider} =
      cond do
        busy == 0 and start == 1 and pair == 1 ->
          {1, sclk, word >>> 31 &&& 1, word, 31, reload}

        busy == 0 and start == 1 ->
          {1, sclk, word >>> 15 &&& 1, word <<< 16, 15, reload}

        busy == 0 ->
          {busy, sclk, mosi, shift, remaining, divider}

        divider != 0 ->
          {busy, sclk, mosi, shift, remaining, divider - 1}

        sclk == 0 ->
          {busy, 1, mosi, shift, remaining, reload}

        remaining == 0 ->
          {0, 0, mosi, shift, remaining, reload}

        true ->
          {busy, 0, shift >>> 30 &&& 1, shift <<< 1, remaining - 1, reload}
      end

    {{busy, sclk, mosi}, {busy, sclk, mosi, shift, remaining, divider}}
  end

  definstance lcd_transmit, on: :fpga do
    {input(:vp_start), input(:vp_pair), input(:vp_word)}
    |> to_clocked(:sys)
    |> transform(0, &spi_step/2)
    |> output([:vp_busy, :vp_lcd_clk, :vp_lcd_data])
  end

  defhls spi_pins({touch_cs, lcd_clk, lcd_data, touch_clk, touch_data} :: {u1, u1, u1, u1, u1}) ::
           {u1, u1, u1} do
    if touch_cs == 1 do
      {1, lcd_clk, lcd_data}
    else
      {0, touch_clk, touch_data}
    end
  end

  defhls adc_command(index :: u2) :: u24 do
    cond do
      index == 0 -> 0xB10000
      index == 1 -> 0xD10000
      index == 2 -> 0x910000
      true -> 0x900000
    end
  end

  defhls poll_step(
           {grant, miso} :: {u1, u1},
           {cs, sclk, mosi, poll, divider, index, bit, tx, rx, pressure, down, x, y} ::
             {u1, u1, u1, u32, u16, u2, u5, u24, u24, u1, u1, u12, u12}
         ) ::
           {{u1, u1, u1, u1, u1, u1, u12, u12},
            {u1, u1, u1, u32, u16, u2, u5, u24, u24, u1, u1, u12, u12}} do
    reload = @touch_divider_reload
    interval = @poll_reload
    next_poll = if poll == 0, do: 0, else: poll - 1

    {next_cs, next_sclk, next_mosi, next_poll, next_divider, next_index, next_bit, next_tx,
     next_rx, next_pressure, next_down, next_x, next_y, sample_valid} =
      cond do
        cs == 1 and grant == 1 and poll == 0 ->
          {0, 0, 1, interval, reload, 0, 0, 0xB10000, 0, pressure, down, x, y, 0}

        cs == 1 ->
          {cs, sclk, mosi, next_poll, divider, index, bit, tx, rx, pressure, down, x, y, 0}

        divider != 0 ->
          {cs, sclk, mosi, next_poll, divider - 1, index, bit, tx, rx, pressure, down, x, y, 0}

        sclk == 0 ->
          {cs, 1, mosi, next_poll, reload, index, bit, tx, rx <<< 1 ||| miso, pressure, down, x,
           y, 0}

        bit != 23 ->
          {cs, 0, tx >>> 22 &&& 1, next_poll, reload, index, bit + 1, tx <<< 1, rx, pressure,
           down, x, y, 0}

        index == 3 ->
          {1, 0, 0, next_poll, reload, index, bit, tx, rx, pressure, pressure, x, y, 1}

        true ->
          reading = rx >>> 3 &&& 0xFFF
          following = adc_command(index + 1)
          z1 = if index == 0, do: if(reading >= 80, do: 1, else: 0), else: pressure
          raw_x = if index == 1, do: reading, else: x
          raw_y = if index == 2, do: reading, else: y

          {cs, 0, following >>> 23 &&& 1, next_poll, reload, index + 1, 0, following, 0, z1, down,
           raw_x, raw_y, 0}
      end

    request = if next_poll == 0 or next_cs == 0, do: 1, else: 0

    {{request, next_cs, next_sclk, next_mosi, sample_valid, next_down, next_x, next_y},
     {next_cs, next_sclk, next_mosi, next_poll, next_divider, next_index, next_bit, next_tx,
      next_rx, next_pressure, next_down, next_x, next_y}}
  end

  defhls switch_step(
           {valid, down, hit} :: {u1, u1, u32},
           {pushes, slides, previous_hit, previous_push, older_push, previous_down, older_down,
            held} ::
             {u32, u32, u32, u32, u32, u1, u1, u1}
         ) ::
           {{u32, u32}, {u32, u32, u32, u32, u32, u1, u1, u1}} do
    push_hit = if down == 1, do: hit, else: 0

    if valid == 1 do
      next_pushes =
        (push_hit &&& previous_push) ||| (pushes &&& (push_hit ||| previous_push ||| older_push))

      {next_slides, next_held} =
        cond do
          held == 0 and down == 1 and previous_down == 1 and hit == previous_hit ->
            {bxor(slides, hit), 1}

          down == 0 and previous_down == 0 and older_down == 0 ->
            {slides, 0}

          true ->
            {slides, held}
        end

      {{next_pushes, next_slides},
       {next_pushes, next_slides, hit, push_hit, previous_push, down, previous_down, next_held}}
    else
      {{pushes, slides},
       {pushes, slides, previous_hit, previous_push, older_push, previous_down, older_down, held}}
    end
  end

  EHLS.VirtualPanel.LayoutCircuits.define_levels()
  EHLS.VirtualPanel.LayoutCircuits.define_touch()
end
