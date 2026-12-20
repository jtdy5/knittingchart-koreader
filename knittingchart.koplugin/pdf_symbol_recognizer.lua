--[[--
Lightweight geometric recognizer for common monochrome knitting-chart glyphs.

This is deliberately conservative: it identifies basic shapes and marks
ambiguous cells for review instead of guessing a knitting instruction.
Pattern-specific legends always take precedence over geometric guesses.
]]
local Recognizer = {}

local LABELS = {
    empty = "Blank cell (usually knit / purl depends on pattern)",
    cross = "Cross (often purl / reverse-side stitch; verify pattern key)",
    slash = "Diagonal / (often a decrease; verify pattern key)",
    backslash = "Diagonal \\ (often a decrease; verify pattern key)",
    x_diagonals = "Crossed diagonals (verify pattern key)",
    horizontal = "Horizontal bar (verify pattern key)",
    vertical = "Vertical bar (verify pattern key)",
    dot = "Dot (often a special stitch; verify pattern key)",
    unknown = "Unrecognised symbol — check the PDF legend",
}

local function dark_at(image, x, y)
    local pixel = image:getPixel(x, y)
    return pixel:getColor8().a < 170
end

-- Returns a compact geometric signature. Sampling is bounded so this remains
-- inexpensive on older e-ink devices.
function Recognizer.classify(image, x, y, w, h)
    if w < 5 or h < 5 then
        return "unknown", 0
    end
    local samples =  nine and 9 or 9
    local ink, diag_a, diag_b, horizontal, vertical = 0, 0, 0, 0, 0
    local center_ink = 0
    local total = samples * samples
    for sy = 1, samples do
        for sx = 1, samples do
            local px = math.floor(x + (sx - 0.5) * w / samples)
            local py = math.floor(y + (sy - 0.5) * h / samples)
            if dark_at(image, px, py) then
                ink = ink + 1
                if math.abs(sx - sy) <= 1 then diag_a = diag_a + 1 end
                if math.abs((samples + 1 - sx) - sy) <= 1 then diag_b = diag_b + 1 end
                if math.abs(sy - math.floor((samples + 1) / 2)) <= 1 then horizontal = horizontal + 1 end
                if math.abs(sx - math.floor((samples + 1) / 2)) <= 1 then vertical = vertical + 1 end
                if math.abs(sx - 5) <= 1 and math.abs(sy - 5) <= 1 then center_ink = center_ink + 1 end
            end
        end
    end
    local density = ink / total
    if density < 0.035 then return "empty", 0.62 end
    if density > 0.78 then return "unknown", 0.15 end

    local a, b = diag_a / samples, diag_b / samples
    local hh, vv = horizontal / samples, vertical / samples
    if a > 4.0 and b > 4.0 then return "cross", math.min(0.92, 0.55 + math.min(a,b) * 0.035) end
    if a > 4.2 and b < 2.4 then return "slash", math.min(0.88, 0.52 + a * 0.035) end
    if b > 4.2 and a < 2.4 then return "backslash", math.min(0.88, 0.52 + b * 0.035) end
    if hh > 5.0 and vv > 5.0 and center_ink > 2 then return "cross", 0.58 end
    if hh > 5.0 and hh > vv * 1.35 then return "horizontal", 0.55 end
    if vv > 5.0 and vv > hh * 1.35 then return "vertical", 0.55 end
    if center_ink >= 2 and density < 0.22 then return "dot", 0.48 end
    return "unknown", 0.25
end

function Recognizer.describe(kind)
    return LABELS[kind] or LABELS.unknown
end

function Recognizer.labels()
    return LABELS
end

return Recognizer
