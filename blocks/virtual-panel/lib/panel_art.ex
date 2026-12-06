defmodule EHLS.VirtualPanel.Art do
  @moduledoc false
  import Bitwise

  @width 480
  @height 320
  @size 48
  @surface {20, 30, 46}
  @segments [
    {11, 4, 24, 4},
    {35, 8, 4, 14},
    {35, 26, 4, 14},
    {11, 40, 24, 4},
    {7, 26, 4, 14},
    {7, 8, 4, 14},
    {11, 22, 24, 4},
    {41, 40, 4, 4}
  ]
  @compact_segments [
    {13, 2, 20, 4},
    {33, 6, 4, 10},
    {33, 20, 4, 10},
    {13, 30, 20, 4},
    {9, 20, 4, 10},
    {9, 6, 4, 10},
    {13, 16, 20, 4},
    {40, 30, 4, 4}
  ]
  @styles %{led: 0, push: 1, slide: 2, seven_seg: 3}
  # Five-bit rows of the 5 × 7 label font.
  @glyphs %{
    ?A => [14, 17, 17, 31, 17, 17, 17],
    ?B => [30, 17, 17, 30, 17, 17, 30],
    ?C => [14, 17, 16, 16, 16, 17, 14],
    ?D => [30, 17, 17, 17, 17, 17, 30],
    ?E => [31, 16, 16, 30, 16, 16, 31],
    ?F => [31, 16, 16, 30, 16, 16, 16],
    ?G => [14, 17, 16, 23, 17, 17, 15],
    ?H => [17, 17, 17, 31, 17, 17, 17],
    ?I => [14, 4, 4, 4, 4, 4, 14],
    ?J => [7, 2, 2, 2, 2, 18, 12],
    ?K => [17, 18, 20, 24, 20, 18, 17],
    ?L => [16, 16, 16, 16, 16, 16, 31],
    ?M => [17, 27, 21, 21, 17, 17, 17],
    ?N => [17, 25, 21, 19, 17, 17, 17],
    ?O => [14, 17, 17, 17, 17, 17, 14],
    ?P => [30, 17, 17, 30, 16, 16, 16],
    ?Q => [14, 17, 17, 17, 21, 18, 13],
    ?R => [30, 17, 17, 30, 20, 18, 17],
    ?S => [15, 16, 16, 14, 1, 1, 30],
    ?T => [31, 4, 4, 4, 4, 4, 4],
    ?U => [17, 17, 17, 17, 17, 17, 14],
    ?V => [17, 17, 17, 17, 17, 10, 4],
    ?W => [17, 17, 17, 21, 21, 21, 10],
    ?X => [17, 17, 10, 4, 10, 17, 17],
    ?Y => [17, 17, 10, 4, 4, 4, 4],
    ?Z => [31, 1, 2, 4, 8, 16, 31],
    ?0 => [14, 17, 19, 21, 25, 17, 14],
    ?1 => [4, 12, 4, 4, 4, 4, 14],
    ?2 => [14, 17, 1, 2, 4, 8, 31],
    ?3 => [30, 1, 1, 14, 1, 1, 30],
    ?4 => [2, 6, 10, 18, 31, 2, 2],
    ?5 => [31, 16, 16, 30, 1, 1, 30],
    ?6 => [14, 16, 16, 30, 17, 17, 14],
    ?7 => [31, 1, 2, 4, 8, 8, 8],
    ?8 => [14, 17, 17, 14, 17, 17, 14],
    ?9 => [14, 17, 17, 15, 1, 1, 14],
    ?\s => [0, 0, 0, 0, 0, 0, 0],
    ?- => [0, 0, 0, 31, 0, 0, 0],
    ?_ => [0, 0, 0, 0, 0, 0, 31],
    ?. => [0, 0, 0, 0, 0, 6, 6]
  }

  def layout(columns, rows) do
    pitch_x = min(56, div(@width, columns))
    pitch_y = min(56, div(@height, rows))
    left = div(@width - ((columns - 1) * pitch_x + @size), 2)
    top = div(@height - ((rows - 1) * pitch_y + @size), 2)

    for row <- 0..(rows - 1),
        col <- 0..(columns - 1),
        do: {left + col * pitch_x, top + row * pitch_y}
  end

  def windows(%{parts: [], columns: columns, rows: rows}) do
    for {x, y} <- layout(columns, rows), do: {x, y, @size, @size, 0}
  end

  def windows(%{parts: parts}) do
    height = part_height(parts)
    Enum.flat_map(parts, &part_windows(&1, height))
  end

  defp part_windows(%{kind: :seven_seg, x: x, y: y}, height) do
    segments = if height == @size, do: @segments, else: @compact_segments
    for {dx, dy, w, h} <- segments, do: {x + dx, y + dy, w, h, 3}
  end

  defp part_windows(%{kind: kind, x: x, y: y}, height),
    do: [{x, y, @size, height, Map.fetch!(@styles, kind)}]

  defp part_height(parts), do: if(Enum.any?(parts, &(&1.label != "")), do: 36, else: @size)

  def raw_bounds(%{x: x, y: y}) do
    # X follows raw Y, using the panel driver's calibration and truncation.
    screen_x = &clamp(40 + div((3610 - &1) * 400, 3110), @width)
    screen_y = &clamp(40 + div((&1 - 665) * 240, 2735), @height)

    {x_min, x_max} =
      0..4095 |> Enum.filter(&(screen_y.(&1) in y..(y + @size - 1))) |> Enum.min_max()

    {y_min, y_max} =
      0..4095 |> Enum.filter(&(screen_x.(&1) in x..(x + @size - 1))) |> Enum.min_max()

    {x_min, x_max, y_min, y_max}
  end

  defp clamp(value, size), do: max(0, min(size - 1, value))

  def build(%{parts: [], columns: columns, rows: rows}) do
    backdrop = background(layout(columns, rows), [])
    lenses = for lit <- [false, true], do: for(y <- 0..47, x <- 0..47, do: lens(x, y, lit))
    pack_images([backdrop | lenses])
  end

  def build(%{parts: parts}) do
    backdrop = background(Enum.map(parts, &{&1.x, &1.y}), parts)
    height = part_height(parts)

    sprites =
      for style <- 0..2, lit <- [false, true] do
        for y <- 0..(height - 1), x <- 0..47 do
          source_y = (y + 0.5) * @size / height - 0.5
          source_x = if style == 2, do: x, else: (x - 23.5) * @size / height + 23.5

          if style == 0,
            do: lens(source_x, source_y, lit),
            else: switch_pixel(source_x, source_y, style, lit)
        end
      end

    segments = for rgb <- [{54, 24, 33}, {249, 45, 66}], do: List.duplicate(rgb, 65_536)
    pack_images([backdrop | sprites] ++ segments)
  end

  defp background(layout, parts) do
    {xs, ys} = Enum.unzip(layout)
    left = max(0, Enum.min(xs) - 12)
    right = min(@width, Enum.max(xs) + @size + 12) - 1
    top = max(0, Enum.min(ys) - 24)
    bottom = min(@height, Enum.max(ys) + @size + 24) - 1

    labels =
      for part <- parts,
          {char, i} <- Enum.with_index(String.to_charlist(part.label)),
          {row, dy} <- Enum.with_index(Map.fetch!(@glyphs, char)),
          dx <- 0..4,
          (row &&& 16 >>> dx) != 0,
          into: %{} do
        label_left = part.x + div(@size - (6 * byte_size(part.label) - 1), 2)
        {{label_left + 6 * i + dx, part.y + 39 + dy}, {220, 233, 244}}
      end

    for y <- 0..(@height - 1), x <- 0..(@width - 1) do
      cond do
        is_map_key(labels, {x, y}) -> Map.fetch!(labels, {x, y})
        x < left or x > right or y < top or y > bottom -> {9, 15, 25}
        x == left or x == right or y == top or y == bottom -> {58, 79, 106}
        true -> @surface
      end
    end
  end

  defp lens(x, y, lit) do
    x = (x + 0.5) * 64 / @size - 0.5
    y = (y + 0.5) * 64 / @size - 0.5
    radius = distance(x - 31.5, y - 31.5)

    cond do
      radius >= 31 ->
        @surface

      radius >= 27 ->
        shade = 35 + (63 - trunc(y))
        {shade, shade + 7, shade + 15}

      radius >= 24 ->
        {25, 14, 20}

      true ->
        glow = max(0, 24 - trunc(radius))
        highlight = max(0, 10 - trunc(distance(x - 24, y - 22)))

        if lit do
          {min(255, 155 + 4 * glow + 8 * highlight), 19 + 2 * glow + 16 * highlight,
           23 + 12 * highlight}
        else
          {50 + glow + 8 * highlight, 13 + 4 * highlight, 21 + 5 * highlight}
        end
    end
  end

  defp switch_pixel(x, y, 1, lit) do
    radius = distance(x - 23.5, y - 23.5)

    cond do
      radius >= 21 -> @surface
      radius >= 17 -> {83, 110, 130}
      lit -> {41, 136, 191}
      true -> {41, 65, 86}
    end
  end

  defp switch_pixel(x, y, 2, lit) do
    knob = if lit, do: 26, else: 8

    cond do
      x < 4 or x >= 44 or y < 11 or y >= 37 ->
        @surface

      x == 4 or x == 43 or y == 11 or y == 36 ->
        {83, 110, 130}

      knob <= x and x < knob + 14 and 15 <= y and y < 33 ->
        if lit, do: {101, 204, 135}, else: {179, 192, 199}

      true ->
        {10, 17, 26}
    end
  end

  defp distance(dx, dy), do: :math.sqrt(dx * dx + dy * dy)
  defp rgb565({r, g, b}), do: (r >>> 3) <<< 11 ||| (g >>> 2) <<< 5 ||| b >>> 3

  defp pack_images(images) do
    {runs, {starts, _}} =
      Enum.map_reduce(images, {[], 0}, fn image, {starts, offset} ->
        words =
          image
          |> Stream.map(&rgb565/1)
          |> Stream.chunk_by(& &1)
          |> Enum.flat_map(fn [color | _] = run ->
            for chunk <- Enum.chunk_every(run, 65_536), do: (length(chunk) - 1) <<< 16 ||| color
          end)

        {words, {[offset | starts], offset + length(words)}}
      end)

    {List.flatten(runs), Enum.reverse(starts)}
  end
end
