--[[--
Persist progress and a user-editable legend for captured chart images.
]]

local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")
local lfs = require("libs/libkoreader-lfs")
local bit = require("bit")

local CapturedChartState = {}

local function state_dir()
    local dir = DataStorage:getSettingsDir() .. "/knittingchart"
    if lfs.attributes(dir, "mode") ~= "directory" then
        lfs.mkdir(dir)
    end
    return dir
end

local function hash_key(value)
    local hash = 5381
    value = tostring(value or "chart")
    for i = 1, #value do
        hash = bit.tobit(hash * 33 + value:byte(i))
    end
    if hash < 0 then
        hash = hash + 4294967296
    end
    return string.format("%08x", hash)
end

local function state_path(chart_id)
    return state_dir() .. "/captured-" .. hash_key(chart_id) .. ".lua"
end

function CapturedChartState.legendImagePath(chart_id)
    return state_dir() .. "/legend-" .. hash_key(chart_id) .. ".png"
end

function CapturedChartState.load(chart_id, suggested_rows, suggested_legend)
    local path = state_path(chart_id)
    if lfs.attributes(path, "mode") ~= "file" then
        return {
            total_rows = suggested_rows or 20,
            current_row = 1,
            current_stitch = 1,
            total_stitches = 1,
            current_repeat = 1,
            target_repeats = 1,
            done_rows = {},
            glossary = suggested_legend or "",
            selected_symbols = {},
            cell_overrides = {},
            legend_image = nil,
        }
    end

    local settings = LuaSettings:open(path)
    local state = {
        total_rows = settings:readSetting("total_rows") or suggested_rows or 20,
        current_row = settings:readSetting("current_row") or 1,
        current_stitch = settings:readSetting("current_stitch") or 1,
        total_stitches = settings:readSetting("total_stitches") or 1,
        current_repeat = settings:readSetting("current_repeat") or 1,
        target_repeats = settings:readSetting("target_repeats") or 1,
        done_rows = settings:readSetting("done_rows") or {},
        glossary = settings:readSetting("glossary") or suggested_legend or "",
        selected_symbols = settings:readSetting("selected_symbols") or {},
        cell_overrides = settings:readSetting("cell_overrides") or {},
        legend_image = settings:readSetting("legend_image"),
    }
    settings:close()

    if type(state.total_rows) ~= "number" or state.total_rows < 1 then
        state.total_rows = suggested_rows or 20
    end
    if type(state.current_row) ~= "number" then
        state.current_row = 1
    end
    if type(state.done_rows) ~= "table" then
        state.done_rows = {}
    end
    if type(state.selected_symbols) ~= "table" then state.selected_symbols = {} end
    if type(state.cell_overrides) ~= "table" then state.cell_overrides = {} end
    state.current_row = math.max(1, math.min(state.current_row, state.total_rows))
    state.current_stitch = math.max(1, math.floor(tonumber(state.current_stitch) or 1))
    state.total_stitches = math.max(1, math.floor(tonumber(state.total_stitches) or 1))
    state.current_stitch = math.min(state.current_stitch, state.total_stitches)
    state.current_repeat = math.max(1, math.floor(tonumber(state.current_repeat) or 1))
    state.target_repeats = math.max(1, math.floor(tonumber(state.target_repeats) or 1))
    return state
end

function CapturedChartState.save(chart_id, state)
    local settings = LuaSettings:open(state_path(chart_id))
    settings:saveSetting("total_rows", state.total_rows)
    settings:saveSetting("current_row", state.current_row)
    settings:saveSetting("current_stitch", state.current_stitch or 1)
    settings:saveSetting("total_stitches", state.total_stitches or 1)
    settings:saveSetting("current_repeat", state.current_repeat or 1)
    settings:saveSetting("target_repeats", state.target_repeats or 1)
    settings:saveSetting("done_rows", state.done_rows or {})
    settings:saveSetting("glossary", state.glossary or "")
    settings:saveSetting("selected_symbols", state.selected_symbols or {})
    settings:saveSetting("cell_overrides", state.cell_overrides or {})
    settings:saveSetting("legend_image", state.legend_image)
    settings:flush()
    settings:close()
end

return CapturedChartState
