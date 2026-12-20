--[[--
Detect chart borders and render a row-marked crop.

The detector looks for long, continuous horizontal and vertical dark lines.
Those are usually the outer chart border and the chart's row grid. If it
cannot find a convincing rectangle, it leaves the supplied panel untouched
and lets the user adjust the four crop edges manually.
]]

local Blitbuffer = require("ffi/blitbuffer")
local SymbolRecognizer = require("pdf_symbol_recognizer")

local ChartImageProcessor = {}

local function gray_at(image, x, y)
    local pixel = image:getPixel(x, y)
    local gray = pixel:getColor8()
    return gray.a
end

local function collect_lines(image, horizontal)
    local width = image:getWidth()
    local height = image:getHeight()
    local length = horizontal and height or width
    local span = horizontal and width or height
    local start_pos = math.floor(span * 0.08)
    local end_pos = math.floor(span * 0.92)
    local sample_step = math.max(1, math.floor((end_pos - start_pos + 1) / 1000))
    local sample_count = math.floor((end_pos - start_pos) / sample_step) + 1
    local groups = {}
    local group_start = nil
    local last_pos = nil

    for pos = 0, length - 1 do
        local dark_count = 0
        for other = start_pos, end_pos, sample_step do
            local x = horizontal and other or pos
            local y = horizontal and pos or other
            if gray_at(image, x, y) < 190 then
                dark_count = dark_count + 1
            end
        end

        local ratio = dark_count / sample_count
        -- A real grid/border line normally covers most of the orthogonal span.
        if ratio >= 0.56 then
            if not group_start then
                group_start = pos
            end
            last_pos = pos
        elseif group_start then
            table.insert(groups, math.floor((group_start + last_pos) / 2))
            group_start = nil
            last_pos = nil
        end
    end

    if group_start then
        table.insert(groups, math.floor((group_start + last_pos) / 2))
    end

    return groups
end

local function clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

function ChartImageProcessor.analyze(image)
    local width = image:getWidth()
    local height = image:getHeight()
    local horizontal = collect_lines(image, true)
    local vertical = collect_lines(image, false)

    local rect = { x = 0, y = 0, w = width, h = height }
    local detected = false

    if #horizontal >= 2 then
        rect.y = horizontal[1]
        rect.h = horizontal[#horizontal] - rect.y + 1
    end
    if #vertical >= 2 then
        rect.x = vertical[1]
        rect.w = vertical[#vertical] - rect.x + 1
    end

    -- Only auto-trim when both axes have at least two strong border/grid lines.
    -- Otherwise preserve the entire panel rather than risk clipping stitches.
    if #horizontal >= 2 and #vertical >= 2 then
        local min_w = math.floor(width * 0.20)
        local min_h = math.floor(height * 0.20)
        if rect.w >= min_w and rect.h >= min_h then
            -- Keep the printed stitch numbers and row labels outside the
            -- grid. A tight border-only crop makes chart navigation harder.
            local pad_x = math.max(2, math.floor(width * 0.06))
            local pad_y = math.max(2, math.floor(height * 0.05))
            local right = rect.x + rect.w
            local bottom = rect.y + rect.h
            rect.x = clamp(rect.x - pad_x, 0, width - 1)
            rect.y = clamp(rect.y - pad_y, 0, height - 1)
            right = clamp(right + pad_x, rect.x + 1, width)
            bottom = clamp(bottom + pad_y, rect.y + 1, height)
            rect.w = right - rect.x
            rect.h = bottom - rect.y
            detected = true
        else
            rect = { x = 0, y = 0, w = width, h = height }
        end
    else
        rect = { x = 0, y = 0, w = width, h = height }
    end

    local row_count
    if #horizontal >= 3 then
        local estimate = #horizontal - 1
        if estimate >= 2 and estimate <= 300 then
            row_count = estimate
        end
    end

    -- Recognise cell glyphs only when a plausible grid exists. The
    -- classifier is intentionally conservative and returns confidence values;
    -- it never silently turns an uncertain glyph into a knitting instruction.
    local symbol_cells = {}
    if #horizontal >= 3 and #vertical >= 3
        and (#horizontal - 1) * (#vertical - 1) <= 5000 then
        for ri = 1, #horizontal - 1 do
            local row = {}
            local y1, y2 = horizontal[ri], horizontal[ri + 1]
            for ci = 1, #vertical - 1 do
                local x1, x2 = vertical[ci], vertical[ci + 1]
                local kind, confidence = SymbolRecognizer.classify(
                    image, x1 + 2, y1 + 2,
                    math.max(1, x2 - x1 - 4), math.max(1, y2 - y1 - 4)
                )
                row[ci] = { kind = kind, confidence = confidence }
            end
            symbol_cells[ri] = row
        end
    end

    return {
        rect = rect,
        detected = detected,
        horizontal_lines = #horizontal,
        vertical_lines = #vertical,
        grid_rows = math.max(0, #horizontal - 1),
        grid_columns = math.max(0, #vertical - 1),
        symbol_cells = symbol_cells,
        suggested_rows = row_count,
        -- Keep the actual detected grid coordinates in source-image space.
        -- The crop includes padding for printed labels, so the grid is not
        -- necessarily the full crop rectangle.
        horizontal_positions = horizontal,
        vertical_positions = vertical,
        source_width = width,
        source_height = height,
    }
end

function ChartImageProcessor.render(source, rect, total_rows, current_row, detection, current_stitch, total_stitches)
    local width = clamp(math.floor(rect.w), 1, source:getWidth())
    local height = clamp(math.floor(rect.h), 1, source:getHeight())
    local x = clamp(math.floor(rect.x), 0, source:getWidth() - width)
    local y = clamp(math.floor(rect.y), 0, source:getHeight() - height)

    local image = Blitbuffer.new(width, height, source:getType())
    image:blitFrom(source, 0, 0, x, y, width, height)

    total_rows = math.max(1, math.floor(total_rows or 1))
    current_row = clamp(math.floor(current_row or 1), 1, total_rows)

    -- Work in coordinates of the detected chart grid, not the padded crop.
    -- This keeps the marker aligned with printed row numbers and prevents it
    -- from drifting into the labels when the crop contains extra margins.
    local horizontal = detection and detection.horizontal_positions or {}
    local vertical = detection and detection.vertical_positions or {}
    local grid_top = 0
    local grid_bottom = height - 1
    local grid_left = 0
    local grid_right = width - 1

    if #horizontal >= 2 then
        grid_top = horizontal[1] - y
        grid_bottom = horizontal[#horizontal] - y
    end
    if #vertical >= 2 then
        grid_left = vertical[1] - x
        grid_right = vertical[#vertical] - x
    end

    grid_top = clamp(grid_top, 0, height - 1)
    grid_bottom = clamp(grid_bottom, grid_top + 1, height - 1)
    grid_left = clamp(grid_left, 0, width - 1)
    grid_right = clamp(grid_right, grid_left + 1, width - 1)

    local row_top
    local row_bottom
    if #horizontal >= 3 then
        -- The detected horizontal rules are ordered top-to-bottom. Knitting
        -- chart row 1 is at the bottom, so select the interval from below.
        local detected_rows = #horizontal - 1
        local row_from_bottom = 0
        if total_rows > 1 then
            row_from_bottom = math.floor(
                ((current_row - 1) * (detected_rows - 1) / (total_rows - 1)) + 0.5
            )
        end
        local top_index = detected_rows - row_from_bottom
        local bottom_index = top_index + 1
        row_top = horizontal[top_index] - y
        row_bottom = horizontal[bottom_index] - y - 1
    else
        -- If only the outer edges were detected, divide the grid itself,
        -- never the extra label padding around it.
        row_top = grid_top + math.floor(
            (grid_bottom - grid_top + 1) * (total_rows - current_row) / total_rows
        )
        row_bottom = grid_top + math.floor(
            (grid_bottom - grid_top + 1) * (total_rows - current_row + 1) / total_rows
        ) - 1
    end

    row_top = clamp(row_top or grid_top, grid_top, grid_bottom)
    row_bottom = clamp(row_bottom or grid_bottom, row_top, grid_bottom)
    local row_height = row_bottom - row_top + 1
    local grid_width = grid_right - grid_left + 1

    if row_height > 3 and grid_width > 4 then
        -- A subtle gray wash makes the active row easy to follow without
        -- hiding stitch symbols. Thick boundary rules remain crisp on e-ink.
        image:darkenRect(grid_left + 1, row_top + 1,
            grid_width - 2, math.max(1, row_height - 2), 0.16)

        local thickness = math.max(2, math.floor(math.min(grid_width, row_height) / 24))
        thickness = math.min(thickness, math.max(1, math.floor(row_height / 3)))
        image:paintRect(grid_left, row_top, grid_width, thickness, Blitbuffer.COLOR_BLACK)
        image:paintRect(grid_left, math.max(row_top, row_bottom - thickness + 1),
            grid_width, thickness, Blitbuffer.COLOR_BLACK)
        -- Short edge ticks distinguish the selected band without drawing
        -- over the row-number or stitch-number labels outside the grid.
        image:paintRect(grid_left, row_top, thickness, row_height, Blitbuffer.COLOR_BLACK)
        image:paintRect(math.max(grid_left, grid_right - thickness + 1),
            row_top, thickness, row_height, Blitbuffer.COLOR_BLACK)
    end

    -- Mark the active stitch cell when the PDF grid has usable vertical
    -- boundaries. Knitting charts conventionally start at the right edge.
    current_stitch = math.max(1, math.floor(current_stitch or 1))
    total_stitches = math.max(1, math.floor(total_stitches or (#vertical - 1)))
    if #vertical >= 3 and #horizontal >= 3 and current_stitch <= total_stitches then
        local col_index = #vertical - current_stitch
        if col_index >= 1 and col_index < #vertical then
            local sx1, sx2 = vertical[col_index] - x, vertical[col_index + 1] - x
            local row_index = #horizontal - current_row
            if row_index >= 1 and row_index < #horizontal then
                local sy1, sy2 = horizontal[row_index] - y, horizontal[row_index + 1] - y
                sx1, sx2 = clamp(sx1, grid_left, grid_right), clamp(sx2, grid_left, grid_right)
                sy1, sy2 = clamp(sy1, grid_top, grid_bottom), clamp(sy2, grid_top, grid_bottom)
                local cw, ch = sx2 - sx1, sy2 - sy1
                if cw > 3 and ch > 3 then
                    local t = math.max(1, math.floor(math.min(cw, ch) / 9))
                    image:paintRect(sx1 + 1, sy1 + 1, cw - 2, t, Blitbuffer.COLOR_BLACK)
                    image:paintRect(sx1 + 1, sy2 - t - 1, cw - 2, t, Blitbuffer.COLOR_BLACK)
                    image:paintRect(sx1 + 1, sy1 + 1, t, ch - 2, Blitbuffer.COLOR_BLACK)
                    image:paintRect(sx2 - t - 1, sy1 + 1, t, ch - 2, Blitbuffer.COLOR_BLACK)
                end
            end
        end
    end

    return image
end

return ChartImageProcessor
