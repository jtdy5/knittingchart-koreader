--[[--
Bit-packed chart model — logic ported from viewer-simple.html.
]]

local ChartModel = {}
ChartModel.__index = ChartModel

local bit = require("bit")

local b64chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

local function b64decode(data)
    data = data:gsub("[^" .. b64chars .. "=]", "")
    local out = {}
    local buffer = 0
    local bits_collected = 0
    for i = 1, #data do
        local c = data:sub(i, i)
        if c == "=" then
            break
        end
        local val = b64chars:find(c, 1, true)
        if not val then
            break
        end
        val = val - 1
        buffer = buffer * 64 + val
        bits_collected = bits_collected + 6
        while bits_collected >= 8 do
            bits_collected = bits_collected - 8
            local byte = math.floor(buffer / (2 ^ bits_collected)) % 256
            table.insert(out, string.char(byte))
            buffer = buffer % (2 ^ bits_collected)
        end
    end
    return table.concat(out)
end

--- MSB-first bit stream (matches JS unpackBits / Python _pack_rows).
function ChartModel.unpack_bits(b64, total_bits)
    local bin = b64decode(b64)
    local out = {}
    local bit_index = 0
    for i = 1, #bin do
        if bit_index >= total_bits then
            break
        end
        local byte = bin:byte(i)
        for b = 7, 0, -1 do
            if bit_index >= total_bits then
                break
            end
            out[bit_index + 1] = bit.band(bit.rshift(byte, b), 1)
            bit_index = bit_index + 1
        end
    end
    return out
end

function ChartModel.new(data)
    if type(data) ~= "table" then
        error("chart data must be a table")
    end
    if not data.cols or not data.rowCount or not data.bits or not data.rowNumbers then
        error("chart data missing cols, rowCount, bits, or rowNumbers")
    end
    local self = setmetatable({}, ChartModel)
    self.data = data
    self.cols = data.cols
    self.row_count = data.rowCount
    self.row_numbers = data.rowNumbers
    self.cell_px = data.cellPx or 22
    self.title = data.title or "Knitting chart"
    self.chart_id = data.chartId or "unknown"
    local total = self.row_count * self.cols
    self.bits = ChartModel.unpack_bits(data.bits, total)
    return self
end

function ChartModel:row_cells(row_index)
    local start = row_index * self.cols
    local cells = {}
    for c = 0, self.cols - 1 do
        cells[c + 1] = self.bits[start + c + 1] or 0
    end
    return cells
end

function ChartModel:row_index_for_number(num)
    for i = 0, #self.row_numbers - 1 do
        if self.row_numbers[i + 1] == num then
            return i
        end
    end
    return 0
end

function ChartModel:should_invert_row(row_number, invert_parity)
    if invert_parity == "even" then
        return row_number % 2 == 0
    end
    if invert_parity == "odd" then
        return row_number % 2 == 1
    end
    return false
end

function ChartModel:cell_dark(raw, row_num, active, state)
    local dark = raw
    if state.invert_chart then
        dark = dark == 1 and 0 or 1
    end
    if active and self:should_invert_row(row_num, state.invert_parity) then
        dark = dark == 1 and 0 or 1
    end
    return dark == 1
end

function ChartModel:is_row_done(state, ri)
    if not state.done_rows then
        return false
    end
    local key = tostring(self.row_numbers[ri + 1])
    return state.done_rows[key] == true
end

function ChartModel:toggle_row_done(state, ri)
    if not state.done_rows then
        state.done_rows = {}
    end
    local key = tostring(self.row_numbers[ri + 1])
    if state.done_rows[key] then
        state.done_rows[key] = nil
    else
        state.done_rows[key] = true
    end
end

return ChartModel
