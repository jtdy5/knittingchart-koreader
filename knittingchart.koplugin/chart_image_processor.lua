--[[--
Detect chart borders and render a row-marked crop.

The detector looks for long, continuous horizontal and vertical dark lines.
Those are usually the outer chart border and the chart's row grid. If it
cannot find a convincing rectangle, it leaves the supplied panel untouched
and lets the user adjust the four crop edges manually.
]]

local Blitbuffer = require("ffi/blitbuffer")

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

    return {
        rect = rect,
        detected = detected,
        horizontal_lines = #horizontal,
        vertical_lines = #vertical,
        suggested_rows = row_count,
        source_width = width,
        source_height = height,
    }
end

function ChartImageProcessor.render(source, rect, total_rows, current_row)
    local width = clamp(math.floor(rect.w), 1, source:getWidth())
    local height = clamp(math.floor(rect.h), 1, source:getHeight())
    local x = clamp(math.floor(rect.x), 0, source:getWidth() - width)
    local y = clamp(math.floor(rect.y), 0, source:getHeight() - height)

    local image = Blitbuffer.new(width, height, source:getType())
    image:blitFrom(source, 0, 0, x, y, width, height)

    -- Highlight the active knitting row. Row 1 is at the bottom, as in
    -- conventional knitting charts. Draw a strong outline rather than
    -- covering stitches with an opaque fill.
    total_rows = math.max(1, math.floor(total_rows or 1))
    current_row = clamp(math.floor(current_row or 1), 1, total_rows)
    local row_top = math.floor(height * (total_rows - current_row) / total_rows)
    local row_bottom = math.floor(height * (total_rows - current_row + 1) / total_rows) - 1
    row_bottom = clamp(row_bottom, row_top, height - 1)
    local row_height = row_bottom - row_top + 1
    -- A thicker four-sided outline is easier to spot on e-ink than the
    -- previous hairline border. Keep it at the row edges so symbols remain
    -- unobscured; use a minimum of two pixels on typical chart crops.
    local thickness = math.max(2, math.floor(math.min(width, height) / 260))
    thickness = math.min(thickness, math.max(1, math.floor(row_height / 3)))

    image:paintRect(0, row_top, width, thickness, Blitbuffer.COLOR_BLACK)
    image:paintRect(0, math.max(row_top, row_bottom - thickness + 1),
        width, thickness, Blitbuffer.COLOR_BLACK)
    image:paintRect(0, row_top, thickness, row_bottom - row_top + 1,
        Blitbuffer.COLOR_BLACK)
    image:paintRect(width - thickness, row_top, thickness, row_bottom - row_top + 1,
        Blitbuffer.COLOR_BLACK)

    return image
end

return ChartImageProcessor
