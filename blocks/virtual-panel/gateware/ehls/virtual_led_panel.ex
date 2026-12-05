defmodule EHLS.VirtualPanel.RenderPorts do
  @moduledoc false
  def soc, do: :litex
  def blocks, do: %{}
  def waits, do: []
  def types, do: %{}
  def gateware, do: "ehls_render_ports"

  def level_ports(_) do
    %{
      command: %{direction: :in, width: 42, ports: [:command], clock: :sys},
      pins: %{direction: :out, width: 80, ports: [:pins]}
    }
  end
end

defmodule EHLS.VirtualPanel.Render do
  @moduledoc false
  use EHLS, blocks: [EHLS.VirtualPanel.RenderPorts]
  import Bitwise

  @ticks_per_ms System.fetch_env!("EHLS_PANEL_TICKS_PER_MS") |> String.to_integer()
  @spi_gap_reload System.fetch_env!("EHLS_PANEL_SPI_GAP_RELOAD") |> String.to_integer()
  # Run-length art: each word is {run - 1 :: u16, RGB565 :: u16}. In block RAM (rom: [:art] below),
  # read at the address field of the state.
  @art EHLS.Data.read!(System.fetch_env!("EHLS_PANEL_ART"), width: 32)
  @rom_mask (1 <<< length(Integer.digits(length(@art) - 1, 2))) - 1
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
    x_end = (geometry >>> 9) &&& 0x1FF
    y_start = (geometry >>> 18) &&& 0x1FF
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

  defhls step(command :: u42,
    {phase, resume, delay, init_index, window_index, background, booting, turn_on,
     boot_slot, window_slot, scan_slot, pixels, address, run, color, gap,
     pair, first_pending, first_pixel, word, cs, dc, reset_n} ::
    {u4, u4, u32, u7, u4, u1, u1, u1, u8, u8, u8, u18, u32, u16, u16, u16,
     u1, u1, u16, u32, u1, u1, u1}) ::
    {{u4, u7, u4, u1, u1, u1, u8, u8, u8, u1, u1, u32, u1, u1, u1, u1},
     {u4, u4, u32, u7, u4, u1, u1, u1, u8, u8, u8, u18, u32, u16, u16, u16,
      u1, u1, u16, u32, u1, u1, u1}} do
    busy = (command &&& 1) == 1
    pause = ((command >>> 1) &&& 1) == 1
    slot_on = (command >>> 2) &&& 1
    changed = ((command >>> 3) &&& 1) == 1
    boot_last = ((command >>> 4) &&& 1) == 1
    scan_last = ((command >>> 5) &&& 1) == 1
    payload = (command >>> 6) &&& 0xFFFFFFFFF
    gap_reload = @spi_gap_reload
    kind = (payload >>> 8) &&& 3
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
        send -> @phase_gap_wait
        phase == @phase_reset_start -> @phase_reset_wait
        phase == @phase_reset_wait -> if delay == 0, do: @phase_wake_wait, else: phase
        phase == @phase_wake_wait or phase == @phase_init_wait -> if delay == 0, do: @phase_init, else: phase
        phase == @phase_init -> if kind == 2, do: @phase_init_wait, else: @phase_setup
        phase == @phase_setup -> @phase_window
        phase == @phase_rom_wait -> @phase_run
        phase == @phase_run -> @phase_pixel
        phase == @phase_pixel -> @phase_pixel_done
        first_done -> if background == 1 or (booting == 1 and not boot_last), do: @phase_setup, else: @phase_idle
        more_pixels -> if run == 0, do: @phase_rom_wait, else: @phase_pixel
        phase == @phase_idle -> if not pause and changed, do: @phase_setup, else: phase
        phase == @phase_gap_wait -> if begin_spi, do: @phase_start_spi, else: phase
        phase == @phase_start_spi -> @phase_wait_spi
        phase == @phase_wait_spi -> if busy, do: phase, else: resume
        true -> @phase_reset_wait
      end

    next_delay =
      cond do
        phase == @phase_reset_start -> @reset_delay
        phase == @phase_reset_wait and delay == 0 -> @wake_delay
        phase == @phase_init and kind == 2 -> @wake_delay
        (phase == @phase_reset_wait or phase == @phase_wake_wait or phase == @phase_init_wait) and delay != 0 -> delay - 1
        true -> delay
      end

    next_address =
      cond do
        phase == @phase_setup -> if background == 1, do: 0, else: (payload >>> 12) &&& @rom_mask
        more_pixels and run == 0 -> (address + 1) &&& @rom_mask
        true -> address
      end

    next_pixels =
      cond do
        phase == @phase_setup -> if background == 1, do: 153600, else: payload &&& 0xFFF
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
        init_send -> {kind, 0, payload &&& 0xFF, @phase_init}
        window_send ->
          is_data = if window_index == 0 or window_index == 5 or window_index == 10, do: 0, else: 1
          bounds = if background == 1, do: (479 <<< 9) ||| (319 <<< 27), else: payload
          {is_data, 0, window_byte(window_index, bounds), if(window_index == 10, do: @phase_run, else: @phase_window)}
        pixel_send -> {1, 1, (first_pixel <<< 16) ||| color, @phase_pixel_done}
        true -> {dc, pair, word, resume}
      end

    next_gap = if send, do: gap_reload, else: if(phase == @phase_gap_wait and gap != 0, do: gap - 1, else: gap)
    next_init = if phase == @phase_init, do: init_index + 1, else: init_index
    next_window = if phase == @phase_setup, do: 0, else: if(phase == @phase_window, do: window_index + 1, else: window_index)
    next_background = if first_done, do: 0, else: background
    next_booting = if first_done and background == 0 and boot_last, do: 0, else: booting
    next_on = if phase == @phase_setup, do: slot_on, else: turn_on
    next_boot_slot = if first_done and background == 0 and booting == 1 and not boot_last, do: boot_slot + 1, else: boot_slot
    next_window_slot = if phase == @phase_setup, do: if(booting == 1, do: boot_slot, else: scan_slot), else: window_slot
    advance_scan = (phase == @phase_setup and booting == 0) or (phase == @phase_idle and not pause and not changed)
    next_scan = if advance_scan, do: if(scan_last, do: 0, else: scan_slot + 1), else: scan_slot
    next_color = if phase == @phase_run, do: art &&& 0xFFFF, else: color
    next_pending = if phase == @phase_setup, do: 0, else: if(phase == @phase_pixel, do: 1 - first_pending, else: first_pending)
    next_first = if phase == @phase_pixel and first_pending == 0, do: color, else: first_pixel
    next_reset = if phase == @phase_reset_start, do: 0, else: if(phase == @phase_reset_wait and delay == 0, do: 1, else: reset_n)
    start = if begin_spi, do: 1, else: 0
    mark_drawn = if draw_done, do: 1, else: 0

    {{next_phase, next_init, next_window, next_background, next_booting, next_on,
      next_boot_slot, next_window_slot, next_scan, start, next_pair,
      next_word, next_cs, next_dc, next_reset, mark_drawn},
     {next_phase, next_resume, next_delay, next_init, next_window, next_background, next_booting, next_on,
      next_boot_slot, next_window_slot, next_scan, next_pixels, next_address, next_run, next_color, next_gap,
      next_pair, next_pending, next_first, next_word, next_cs, next_dc, next_reset}}
  end

  definstance renderer, on: :fpga do
    input(:command)
    |> to_clocked(:sys)
    |> transform({14, 0, 0, 0, 0, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 1}, &step/2,
      rom: [:art], initial: {14, 0, 0, 1, 1, 0, 0, 0, 0, 0, 0, 0, 1, 0, 1, 0})
    |> output(:pins)
  end
end
