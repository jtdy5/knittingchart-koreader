#!/usr/bin/env lua
--[[--
Bit unpack smoke test (run on device or: lua tests/bit_unpack_spec.lua from repo root).
Uses tests/fixtures/synthetic.kchart — a tiny public-domain pattern, not a commercial chart.
]]

local ChartModel = require("chart_model")

local FIXTURE = "synthetic.kchart"

local function read_fixture()
    local paths = {
        "tests/fixtures/" .. FIXTURE,
        "../tests/fixtures/" .. FIXTURE,
    }
    for _, path in ipairs(paths) do
        local f = io.open(path, "rb")
        if f then
            local text = f:read("*a")
            f:close()
            return text
        end
    end
    return nil, "missing " .. FIXTURE .. " fixture"
end

local function assert_eq(a, b, msg)
    if a ~= b then
        error(string.format("%s: expected %s got %s", msg, tostring(b), tostring(a)))
    end
end

local function run()
    local text, err = read_fixture()
    if not text then
        print("SKIP bit_unpack_spec:", err)
        return
    end
    local JSON = require("json")
    local doc = JSON.decode(text)
    local model = ChartModel.new(doc)
    assert_eq(model.cols, 4, "cols")
    assert_eq(model.row_count, 3, "row_count")
    assert_eq(#model.bits, 3 * 4, "bit length")
    local first_row = model:row_cells(0)
    assert_eq(#first_row, 4, "first row width")
    assert_eq(first_row[1], 1, "r0c0")
    assert_eq(first_row[2], 0, "r0c1")
    assert_eq(first_row[3], 1, "r0c2")
    assert_eq(first_row[4], 0, "r0c3")
    print("bit_unpack_spec: OK")
end

run()
