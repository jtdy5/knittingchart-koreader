--[[--
Load .kchart JSON or knitting payload embedded in *-simple.html.
]]

local JSON = require("json")
local util = require("util")
local ChartLoader = {}

local function read_all(path)
    local f = io.open(path, "rb")
    if not f then
        return nil, "cannot open file"
    end
    local data = f:read("*a")
    f:close()
    return data
end

--- True for *-simple.html (or similar) from the knittingchart exporter, not arbitrary HTML.
function ChartLoader.looks_like_knitting_html(head)
    if type(head) ~= "string" or head == "" then
        return false
    end
    if not head:find('"bits"', 1, true) or not head:find("rowCount", 1, true) then
        return false
    end
    if head:find("var%s+DATA%s*=", 1) and head:find("var%s+CELL%s*=", 1) then
        return true
    end
    if head:find('"format"%s*:%s*"knittingchart"', 1) then
        return true
    end
    return false
end

function ChartLoader.parse_kchart_text(text)
    local ok, doc = pcall(JSON.decode, text)
    if not ok then
        return nil, "invalid JSON: " .. tostring(doc)
    end
    if type(doc) ~= "table" then
        return nil, "invalid JSON"
    end
    if doc.format ~= "knittingchart" or doc.version ~= 1 then
        return nil, "unsupported .kchart version"
    end
    if not doc.bits or not doc.rowCount or not doc.cols then
        return nil, "missing chart fields"
    end
    return doc
end

function ChartLoader.parse_simple_html(text)
    if not ChartLoader.looks_like_knitting_html(text) then
        return nil, "not a knitting chart HTML file"
    end
    local json_str = text:match("var%s+DATA%s*=%s*(.-);%s*\n%s*var%s+CELL")
    if not json_str then
        json_str = text:match("var%s+DATA%s*=%s*(.-);")
    end
    if not json_str then
        return nil, "could not find embedded DATA"
    end
    local ok, payload = pcall(JSON.decode, json_str)
    if not ok or type(payload) ~= "table" then
        return nil, "invalid embedded DATA JSON"
    end
    local chart_id = text:match('var%s+CHART_ID%s*=%s*"([^"]+)"') or "html"
    local cell_px = tonumber(text:match("var%s+CELL%s*=%s*(%d+)")) or 22
    local title = text:match("<title>(.-)</title>") or "Knitting chart"
    title = title:gsub("%s*— knitting chart%s*$", "")
    return {
        format = "knittingchart",
        version = 1,
        title = title,
        chartId = chart_id,
        cellPx = cell_px,
        cols = payload.cols,
        rowNumbers = payload.rowNumbers,
        rowCount = payload.rowCount,
        bits = payload.bits,
        segments = payload.segments,
    }
end

function ChartLoader.load(path)
    local text, err = read_all(path)
    if not text then
        return nil, err
    end
    local ext = util.getFileNameSuffix(path):lower()
    if ext == "kchart" then
        return ChartLoader.parse_kchart_text(text)
    end
    if ext == "html" or ext == "htm" then
        return ChartLoader.parse_simple_html(text)
    end
    return nil, "unsupported file type"
end

return ChartLoader
