--[[--
Lightweight geometric recognizer for common monochrome knitting-chart glyphs.

This is deliberately conservative: it identifies basic shapes and marks
ambiguous cells for review instead of guessing a knitting instruction.
Pattern-specific legends always take precedence over geometric guesses.
]]
local Recognizer = {}
local StitchSymbols = require("stitch_symbols")

local CATALOG = {
    { id="knit", symbol="□", name="Knit on RS / purl on WS", group="Basic" },
    { id="purl", symbol="■", name="Purl on RS / knit on WS", group="Basic" },
    { id="color_purl", symbol="▬", name="Purl on RS / knit on WS (color chart)", group="Basic" },
    { id="yo", symbol="○", name="Yarn over (YO)", group="Basic" },
    { id="k2tog", symbol="/", name="K2tog on RS / p2tog on WS", group="Decreases" },
    { id="p2tog", symbol="\\", name="P2tog on RS / k2tog on WS", group="Decreases" },
    { id="ssk", symbol="\\", name="SSK on RS / SSP on WS", group="Decreases" },
    { id="ssp", symbol="/", name="SSP on RS / SSK on WS", group="Decreases" },
    { id="k1fb", symbol="└", name="Knit front and back (K1fb)", group="Increases" },
    { id="m1", symbol="M", name="Make 1 knitwise (M1)", group="Increases" },
    { id="m1p", symbol="MP", name="Make 1 purlwise (M1)", group="Increases" },
    { id="inc_right", symbol="↗", name="Right-slanting increase", group="Increases" },
    { id="inc_left", symbol="↖", name="Left-slanting increase", group="Increases" },
    { id="slip_wyb", symbol="∨", name="Slip 1 purlwise with yarn in back", group="Other" },
    { id="slip_wyf", symbol="∧", name="Slip 1 purlwise with yarn in front", group="Other" },
    { id="k3tog", symbol="↗", name="K3tog on RS / p3tog on WS", group="Decreases" },
    { id="p3tog", symbol="•", name="P3tog on RS / k3tog on WS", group="Decreases" },
    { id="bobble", symbol="•", name="Bobble", group="Other" },
    { id="cable_11rc", symbol="╳", name="1/1 right cable (1/1 RC)", group="Cables" },
    { id="cable_11lc", symbol="╳", name="1/1 left cable (1/1 LC)", group="Cables" },
    { id="cable_11rpc", symbol="╳", name="1/1 right purl cable (1/1 RPC)", group="Cables" },
    { id="cable_11lpc", symbol="╳", name="1/1 left purl cable (1/1 LPC)", group="Cables" },
    { id="cable_21rc", symbol="╳", name="2/1 right cable (2/1 RC)", group="Cables" },
    { id="cable_21lc", symbol="╳", name="2/1 left cable (2/1 LC)", group="Cables" },
    { id="cable_22rc", symbol="╳", name="2/2 right cable (2/2 RC)", group="Cables" },
    { id="cable_22lc", symbol="╳", name="2/2 left cable (2/2 LC)", group="Cables" },
    { id="cable_22rpc", symbol="╳", name="2/2 right purl cable (2/2 RPC)", group="Cables" },
    { id="cable_22lpc", symbol="╳", name="2/2 left purl cable (2/2 LPC)", group="Cables" },
    { id="cable_32rc", symbol="╳", name="3/2 right cable (3/2 RC)", group="Cables" },
    { id="cable_32lc", symbol="╳", name="3/2 left cable (3/2 LC)", group="Cables" },
    { id="cable_32rpc", symbol="╳", name="3/2 right purl cable (3/2 RPC)", group="Cables" },
    { id="cable_32lpc", symbol="╳", name="3/2 left purl cable (3/2 LPC)", group="Cables" },
}

local LABELS = {
    empty = "Blank cell (usually knit / purl depends on pattern)",
    cross = "Cross (often purl / reverse-side stitch; verify pattern key)",
    slash = "Diagonal / (often a decrease; verify pattern key)",
    backslash = "Diagonal \\ (often a decrease; verify pattern key)",
    x_diagonals = "Crossed diagonals (verify pattern key)",
    horizontal = "Horizontal bar (verify pattern key)",
    vertical = "Vertical bar (verify pattern key)",
    dot = "Dot (bobble or special stitch; verify pattern key)",
    yo = "Yarn over (YO)",
    filled = "Purl on RS / knit on WS (or no-stitch area; check pattern key)",
    plus = "Cross/plus symbol — check pattern key",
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
    local samples = 9
    local ink, diag_a, diag_b, horizontal, vertical = 0, 0, 0, 0, 0
    local center_ink = 0
    local ring_ink, ring_samples = 0, 0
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
                local radius = math.sqrt((sx - 5)^2 + (sy - 5)^2)
                if radius >= 2.4 and radius <= 4.2 then ring_ink = ring_ink + 1 end
            end
            local radius = math.sqrt((sx - 5)^2 + (sy - 5)^2)
            if radius >= 2.4 and radius <= 4.2 then ring_samples = ring_samples + 1 end
        end
    end
    local density = ink / total
    if density < 0.035 then return "empty", 0.62 end
    if density > 0.78 then return "filled", 0.68 end

    local a, b = diag_a / samples, diag_b / samples
    local hh, vv = horizontal / samples, vertical / samples
    local ring_ratio = ring_samples > 0 and ring_ink / ring_samples or 0
    if ring_ratio > 0.62 and center_ink <= 3 then return "yo", 0.72 end
    if a > 4.0 and b > 4.0 then return "cross", math.min(0.92, 0.55 + math.min(a,b) * 0.035) end
    if a > 4.2 and b < 2.4 then return "slash", math.min(0.88, 0.52 + a * 0.035) end
    if b > 4.2 and a < 2.4 then return "backslash", math.min(0.88, 0.52 + b * 0.035) end
    if hh > 5.0 and vv > 5.0 and center_ink > 2 then return "plus", 0.60 end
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

function Recognizer.catalog()
    local combined = {}
    for _, entry in ipairs(CATALOG) do
        table.insert(combined, entry)
    end
    for i, entry in ipairs(StitchSymbols.entries) do
        table.insert(combined, {
            id = "jis_" .. tostring(i),
            symbol = entry.symbol,
            name = entry.name,
            definition = entry.definition,
            group = "JIS reference",
        })
    end
    return combined
end

function Recognizer.getCatalogEntry(id)
    for _, entry in ipairs(Recognizer.catalog()) do
        if entry.id == id then return entry end
    end
end

return Recognizer
