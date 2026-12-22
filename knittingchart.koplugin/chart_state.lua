--[[--
Persist viewer state (replaces browser localStorage).
]]

local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")
local lfs = require("libs/libkoreader-lfs")

local ChartState = {}

local function state_dir()
    local dir = DataStorage:getSettingsDir() .. "/knittingchart"
    if lfs.attributes(dir, "mode") ~= "directory" then
        lfs.mkdir(dir)
    end
    return dir
end

local function safe_chart_id(chart_id)
    chart_id = tostring(chart_id or "unknown")
    chart_id = chart_id:gsub("[^%w%-]", "_")
    if chart_id == "" then
        chart_id = "unknown"
    end
    return chart_id
end

local function state_path(chart_id)
    return string.format("%s/%s.lua", state_dir(), safe_chart_id(chart_id))
end

function ChartState.default_state(model)
    return {
        selected_row = model.row_numbers[1],
        selected_stitch = model.cols,
        invert_parity = "off",
        invert_chart = false,
        done_rows = {},
    }
end

function ChartState.load(chart_id, model)
    local path = state_path(chart_id)
    if lfs.attributes(path, "mode") ~= "file" then
        return ChartState.default_state(model)
    end
    local settings = LuaSettings:open(path)
    local state = {
        selected_row = settings:readSetting("selected_row") or model.row_numbers[1],
        selected_stitch = settings:readSetting("selected_stitch") or model.cols,
        invert_parity = settings:readSetting("invert_parity") or "off",
        invert_chart = settings:isTrue("invert_chart"),
        done_rows = settings:readSetting("done_rows") or {},
    }
    if type(state.done_rows) ~= "table" then
        state.done_rows = {}
    end
    settings:close()
    if state.invert_parity ~= "even" and state.invert_parity ~= "odd" then
        state.invert_parity = "off"
    end
    state.selected_stitch = tonumber(state.selected_stitch) or model.cols
    if state.selected_stitch < 1 then state.selected_stitch = 1 end
    if state.selected_stitch > model.cols then state.selected_stitch = model.cols end
    local row_ok = false
    for i = 1, #model.row_numbers do
        if model.row_numbers[i] == state.selected_row then
            row_ok = true
            break
        end
    end
    if not row_ok then
        state.selected_row = model.row_numbers[1]
    end
    return state
end

function ChartState.save(chart_id, state)
    local settings = LuaSettings:open(state_path(chart_id))
    settings:saveSetting("selected_row", state.selected_row)
    settings:saveSetting("selected_stitch", state.selected_stitch or 1)
    settings:saveSetting("invert_parity", state.invert_parity)
    settings:saveSetting("invert_chart", state.invert_chart)
    settings:saveSetting("done_rows", state.done_rows or {})
    settings:flush()
    settings:close()
end

function ChartState.reset(chart_id)
    local path = state_path(chart_id)
    if lfs.attributes(path, "mode") == "file" then
        os.remove(path)
    end
end

return ChartState
