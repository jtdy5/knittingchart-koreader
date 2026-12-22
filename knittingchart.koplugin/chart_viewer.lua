--[[--
Full-screen knitting chart viewer (KOReader).
]]

local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local ButtonDialog = require("ui/widget/buttondialog")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local ScrollableContainer = require("ui/widget/container/scrollablecontainer")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local TitleBar = require("ui/widget/titlebar")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local Widget = require("ui/widget/widget")
local _ = require("gettext")
local T = require("ffi/util").template

local ChartModel = require("chart_model")
local ChartState = require("chart_state")
local StitchSymbols = require("stitch_symbols")

local Screen = Device.screen
local time = require("ui/time")

local MUTED_LIGHT = Blitbuffer.COLOR_LIGHT_GRAY
local MUTED_DARK = Blitbuffer.COLOR_DARK_GRAY
local ACTIVE_LIGHT = Blitbuffer.COLOR_WHITE
local ACTIVE_DARK = Blitbuffer.COLOR_BLACK

local function done_col_reserve_px()
    return Screen:scaleBySize(28)
end

local function done_col_width(cell)
    local w = math.floor(cell * 0.85)
    local min_w = Screen:scaleBySize(24)
    if w < min_w then
        w = min_w
    end
    return w
end

local function invert_palette_color(color)
    if color == Blitbuffer.COLOR_WHITE then
        return Blitbuffer.COLOR_BLACK
    end
    if color == Blitbuffer.COLOR_BLACK then
        return Blitbuffer.COLOR_WHITE
    end
    if color == Blitbuffer.COLOR_LIGHT_GRAY then
        return Blitbuffer.COLOR_DARK_GRAY
    end
    if color == Blitbuffer.COLOR_DARK_GRAY then
        return Blitbuffer.COLOR_LIGHT_GRAY
    end
    return color
end

local function palette_color(dark, active, done)
    local color
    if active then
        color = dark and ACTIVE_DARK or ACTIVE_LIGHT
    else
        color = dark and MUTED_DARK or MUTED_LIGHT
    end
    if done then
        color = invert_palette_color(color)
    end
    return color
end

--- Fit stitch columns + done column inside the scroll viewport.
local function compute_cell_px(cols, viewport_w)
    local scrollbar_reserve = 3 * Screen:scaleBySize(6)
    local margin = Screen:scaleBySize(16)
    local done_reserve = done_col_reserve_px()
    local usable = viewport_w - scrollbar_reserve - margin - done_reserve
    if usable < cols * 10 then
        usable = viewport_w - scrollbar_reserve - done_reserve
    end
    local cell = math.floor(usable / math.max(cols, 1))
    cell = math.max(10, math.min(32, cell))
    while cols * cell > usable and cell > 10 do
        cell = cell - 1
    end
    return cell
end

local function grid_line_style(index, max_count, cell)
    local scale = cell / 14
    local from_anchor = max_count - index
    if from_anchor % 10 == 0 then
        local w = scale * 2.5
        if w < 1 then
            w = 1
        end
        return math.floor(w + 0.5), Blitbuffer.COLOR_GRAY_7
    end
    if from_anchor % 5 == 0 then
        local w = scale * 1.25
        if w < 0.75 then
            w = 0.75
        end
        return math.max(1, math.floor(w + 0.5)), Blitbuffer.COLOR_GRAY_9
    end
    local w = scale * 0.5
    if w < 0.5 then
        w = 0.5
    end
    return math.max(1, math.floor(w + 0.5)), Blitbuffer.COLOR_GRAY_E
end

local ChartCanvas = Widget:extend{
    model = nil,
    state = nil,
    last_sel = -1,
    _bb = nil,
}

function ChartCanvas:init()
    local cell = self.model.cell_px
    self.done_col_w = done_col_width(cell)
    self.stitch_w = self.model.cols * cell
    self.dimen = Geom:new{
        w = self.stitch_w + self.done_col_w,
        h = self.model.row_count * cell,
    }
    self:full_draw()
end

function ChartCanvas:free_buffer()
    if self._bb then
        self._bb:free()
        self._bb = nil
    end
end

function ChartCanvas:onCloseWidget()
    self:free_buffer()
end

function ChartCanvas:row_y(ri)
    return (self.model.row_count - 1 - ri) * self.model.cell_px
end

function ChartCanvas:paint_row_to_bb(bb, ri, active)
    local model = self.model
    local cell = model.cell_px
    local row_num = model.row_numbers[ri + 1]
    local cells = model:row_cells(ri)
    local done = model:is_row_done(self.state, ri)
    local y = self:row_y(ri)
    for ci = 0, model.cols - 1 do
        local dark = model:cell_dark(cells[ci + 1], row_num, active, self.state)
        local color = palette_color(dark, active, done)
        bb:paintRect(ci * cell, y, cell, cell, color)
    end
    self:draw_done_cell(bb, ri, active, done)
end

function ChartCanvas:draw_done_cell(bb, ri, active, done)
    local cell = self.model.cell_px
    local x = self.stitch_w
    local y = self:row_y(ri)
    local w = self.done_col_w
    local bg
    if done then
        bg = active and Blitbuffer.COLOR_DARK_GRAY or Blitbuffer.COLOR_LIGHT_GRAY
    else
        bg = active and Blitbuffer.COLOR_LIGHT_GRAY or Blitbuffer.COLOR_WHITE
    end
    bb:paintRect(x, y, w, cell, bg)
    local border = math.max(1, math.floor(cell / 10))
    bb:paintRect(x, y, w, border, ACTIVE_DARK)
    bb:paintRect(x, y + cell - border, w, border, ACTIVE_DARK)
    bb:paintRect(x, y, border, cell, ACTIVE_DARK)
    bb:paintRect(x + w - border, y, border, cell, ACTIVE_DARK)
    local pad = math.max(2, math.floor(cell * 0.22))
    local ix = x + pad
    local iy = y + pad
    local iw = w - 2 * pad
    local ih = cell - 2 * pad
    if done then
        local t = math.max(1, math.floor(border * 0.75))
        bb:paintRect(ix + math.floor(iw * 0.15), iy + math.floor(ih * 0.45), math.floor(iw * 0.35), t, ACTIVE_DARK)
        bb:paintRect(ix + math.floor(iw * 0.35), iy + math.floor(ih * 0.55), math.floor(iw * 0.55), t, ACTIVE_DARK)
    else
        local inner = math.min(iw, ih)
        local ox = x + math.floor((w - inner) / 2)
        local oy = y + math.floor((cell - inner) / 2)
        bb:paintRect(ox, oy, inner, border, ACTIVE_DARK)
        bb:paintRect(ox, oy + inner - border, inner, border, ACTIVE_DARK)
        bb:paintRect(ox, oy, border, inner, ACTIVE_DARK)
        bb:paintRect(ox + inner - border, oy, border, inner, ACTIVE_DARK)
    end
end

function ChartCanvas:draw_highlight(bb, sel)
    local cell = self.model.cell_px
    local w = self.stitch_w
    local y = self:row_y(sel)
    local border = math.max(2, math.floor(cell / 10))
    bb:paintRect(0, y, w, border, ACTIVE_DARK)
    bb:paintRect(0, y + cell - border, w, border, ACTIVE_DARK)
    bb:paintRect(0, y, border, cell, ACTIVE_DARK)
    bb:paintRect(w - border, y, border, cell, ACTIVE_DARK)
end

function ChartCanvas:draw_stitch_highlight(bb, sel)
    local stitch = tonumber(self.state.selected_stitch) or self.model.cols
    if stitch < 1 or stitch > self.model.cols then
        return
    end
    local cell = self.model.cell_px
    local x = (self.model.cols - stitch) * cell
    local y = self:row_y(sel)
    local border = math.max(2, math.floor(cell / 8))
    bb:paintRect(x, y, cell, border, ACTIVE_DARK)
    bb:paintRect(x, y + cell - border, cell, border, ACTIVE_DARK)
    bb:paintRect(x, y, border, cell, ACTIVE_DARK)
    bb:paintRect(x + cell - border, y, border, cell, ACTIVE_DARK)
end

function ChartCanvas:draw_grid_lines(bb)
    local model = self.model
    local cell = model.cell_px
    local w = self.stitch_w + self.done_col_w
    local h = model.row_count * cell
    local ci, ri, line_w, color, x, y

    for ci = 0, model.cols do
        line_w, color = grid_line_style(ci, model.cols, cell)
        x = ci * cell
        if x + line_w > w then
            line_w = w - x
        end
        if line_w > 0 then
            bb:paintRect(x, 0, line_w, h, color)
        end
    end
    for ri = 0, model.row_count do
        line_w, color = grid_line_style(ri, model.row_count, cell)
        y = ri * cell
        if y + line_w > h then
            line_w = h - y
        end
        if line_w > 0 then
            bb:paintRect(0, y, w, line_w, color)
        end
    end
end

function ChartCanvas:full_draw()
    self:free_buffer()
    local bb_type = Screen.bb and Screen.bb:getType()
    self._bb = Blitbuffer.new(self.dimen.w, self.dimen.h, bb_type)
    local sel = self.model:row_index_for_number(self.state.selected_row)
    for ri = 0, self.model.row_count - 1 do
        self:paint_row_to_bb(self._bb, ri, ri == sel)
    end
    self:draw_grid_lines(self._bb)
    self:draw_highlight(self._bb, sel)
    self:draw_stitch_highlight(self._bb, sel)
    self.last_sel = sel
end

function ChartCanvas:update_selection()
    local new_sel = self.model:row_index_for_number(self.state.selected_row)
    if self.last_sel < 0 or new_sel == self.last_sel then
        return
    end
    self:paint_row_to_bb(self._bb, self.last_sel, false)
    self:paint_row_to_bb(self._bb, new_sel, true)
    self:draw_grid_lines(self._bb)
    self:draw_highlight(self._bb, new_sel)
    self.last_sel = new_sel
end

function ChartCanvas:redraw_row(ri)
    local sel = self.model:row_index_for_number(self.state.selected_row)
    self:paint_row_to_bb(self._bb, ri, ri == sel)
    self:draw_grid_lines(self._bb)
    self:draw_highlight(self._bb, sel)
    self:draw_stitch_highlight(self._bb, sel)
end

function ChartCanvas:paintTo(bb, x, y)
    if self._bb then
        bb:blitFrom(self._bb, x, y, 0, 0, self.dimen.w, self.dimen.h)
    end
end

local ChartViewer = InputContainer:extend{
    name = "chart_viewer",
    file = nil,
    model = nil,
    state = nil,
    tap_lock = 0,
    legend_visible = false,
}

function ChartViewer:init()
    self.dimen = Screen:getSize()
    if Device:hasKeys() then
        self.key_events = {
            Close = { { Device.input.group.Back } },
        }
    end
    self.model = ChartModel.new(self.chart_data)
    self.state = ChartState.load(self.model.chart_id, self.model)
    self:build_ui()
    self:update_status()
    self:scroll_to_row()
end

function ChartViewer:onShow()
    UIManager:setDirty(self, "full")
    return true
end

function ChartViewer:guard_tap(fn)
    return function()
        local now = time:now()
        if now - self.tap_lock < 350 then
            return
        end
        self.tap_lock = now
        fn()
    end
end

function ChartViewer:build_ui()
    local toolbar_h = Screen:scaleBySize(150)
    local status_h = Screen:scaleBySize(36)
    local legend_width = self.legend_visible and math.min(
        Screen:scaleBySize(250),
        math.floor(self.dimen.w * 0.34)
    ) or 0
    local chart_w = self.dimen.w - legend_width

    self.title_bar = TitleBar:new{
        width = self.dimen.w,
        align = "left",
        title = self.model.title,
        title_multilines = true,
        with_bottom_line = true,
        close_callback = function()
            self:onClose()
        end,
        show_parent = self,
    }
    local title_h = self.title_bar:getHeight()
    local scroll_h = self.dimen.h - toolbar_h - title_h - status_h
    if scroll_h < Screen:scaleBySize(100) then
        scroll_h = Screen:scaleBySize(100)
    end

    self.model.cell_px = compute_cell_px(self.model.cols, chart_w)
    self.chart_canvas = ChartCanvas:new{
        model = self.model,
        state = self.state,
    }

    local step_scroll_grid = {}
    local cell = self.model.cell_px
    for ri = 0, self.model.row_count - 1 do
        local top = (self.model.row_count - 1 - ri) * cell
        local bottom = top + cell - 1
        step_scroll_grid[ri + 1] = {
            top = top,
            bottom = bottom,
            content_top = top,
            content_bottom = bottom,
        }
    end

    self.scroll = ScrollableContainer:new{
        dimen = Geom:new{
            w = chart_w,
            h = scroll_h,
        },
        show_parent = self,
        step_scroll_grid = step_scroll_grid,
        self.chart_canvas,
    }
    self:install_done_tap_zone()
    self.cropping_widget = self.scroll

    self.status_text = TextWidget:new{
        text = "",
        face = Font:getFace("x_smallinfofont"),
        max_width = self.dimen.w - 2 * Size.padding.default,
    }

    local row_btn_w = math.floor(chart_w / 3) - Size.padding.default
    local stitch_btn_w = math.floor(chart_w / 2) - Size.padding.default
    local mk_btn = function(text, cb, width)
        return Button:new{
            text = text,
            callback = self:guard_tap(cb),
            width = width,
            bordersize = Size.border.thin,
            show_parent = self,
        }
    end

    self.prev_btn = mk_btn(_("PREV ROW"), function()
        self:step_row(-1)
    end, row_btn_w)
    self.next_btn = mk_btn(_("NEXT ROW"), function()
        self:step_row(1)
    end, row_btn_w)
    self.menu_btn = mk_btn(_("Menu"), function()
        self:show_menu()
    end, row_btn_w)
    self.prev_stitch_btn = mk_btn(_("PREV STITCH"), function()
        self:step_stitch(-1)
    end, stitch_btn_w)
    self.next_stitch_btn = mk_btn(_("NEXT STITCH"), function()
        self:step_stitch(1)
    end, stitch_btn_w)

    local nav = HorizontalGroup:new{
        align = "center",
        self.prev_btn,
        self.menu_btn,
        self.next_btn,
    }
    local stitch_nav = HorizontalGroup:new{
        align = "center",
        self.prev_stitch_btn,
        self.next_stitch_btn,
    }

    local chart_area = self.scroll
    if self.legend_visible then
        local legend_widgets = {}
        for _, entry in ipairs(StitchSymbols.entries) do
            table.insert(legend_widgets, TextWidget:new{
                text = entry.symbol .. "  " .. entry.name .. "\n" .. entry.definition,
                face = Font:getFace("smallinfofont"),
                max_width = legend_width - 2 * Size.padding.default,
            })
        end
        self.legend_scroll = ScrollableContainer:new{
            dimen = Geom:new{
                w = legend_width,
                h = scroll_h,
            },
            show_parent = self,
            VerticalGroup:new{
                align = "left",
                unpack(legend_widgets),
            },
        }
        self.legend_panel = FrameContainer:new{
            width = legend_width,
            height = scroll_h,
            background = Blitbuffer.COLOR_LIGHT_GRAY,
            self.legend_scroll,
        }
        chart_area = HorizontalGroup:new{
            align = "left",
            self.scroll,
            self.legend_panel,
        }
    end

    self[1] = FrameContainer:new{
        width = self.dimen.w,
        height = self.dimen.h,
        background = Blitbuffer.COLOR_WHITE,
        VerticalGroup:new{
            align = "left",
            self.title_bar,
            self.status_text,
            chart_area,
            FrameContainer:new{
                width = self.dimen.w,
                height = toolbar_h,
                background = Blitbuffer.COLOR_LIGHT_GRAY,
                VerticalGroup:new{
                    align = "center",
                    nav,
                    stitch_nav,
                },
            },
        },
    }
end

--- Done-column taps: registerTouchZones (do not add nested tables to scroll.ges_events).
function ChartViewer:install_done_tap_zone()
    if self.done_tap_zone_installed or not Device:isTouchDevice() then
        return
    end
    self.done_tap_zone_installed = true
    local viewer = self
    self:registerTouchZones({
        {
            id = "knittingchart_done_col",
            ges = "tap",
            screen_zone = {
                ratio_x = 0,
                ratio_y = 0,
                ratio_w = 1,
                ratio_h = 1,
            },
            handler = function(ges)
                return viewer:handle_done_column_tap(ges)
            end,
        },
    })
end

--- Chart pixels visible inside ScrollableContainer (nil until first layout/paint).
function ChartViewer:scroll_content_rect()
    local scroll = self.scroll
    if not scroll or not scroll.dimen then
        return nil
    end
    if scroll._is_scrollable == nil then
        return nil
    end
    if scroll._is_scrollable == false then
        return scroll.dimen
    end
    if not scroll._crop_w or not scroll._crop_h then
        return nil
    end
    local crop_dx = scroll._crop_dx or 0
    return Geom:new{
        x = scroll.dimen.x + crop_dx,
        y = scroll.dimen.y,
        w = scroll._crop_w,
        h = scroll._crop_h,
    }
end

function ChartViewer:chart_pos_from_tap(ges)
    if not ges or not ges.pos then
        return nil
    end
    local rect = self:scroll_content_rect()
    if not rect then
        return nil
    end
    if not ges.pos:intersectWith(rect) then
        return nil
    end
    local scroll = self.scroll
    local off = scroll:getScrolledOffset()
    local cx = ges.pos.x - rect.x + off.x
    local cy = ges.pos.y - rect.y + off.y
    return cx, cy
end

function ChartViewer:row_index_from_canvas_y(cy)
    local cell = self.model.cell_px
    if cy < 0 then
        return -1
    end
    local row_from_top = math.floor(cy / cell)
    local ri = self.model.row_count - 1 - row_from_top
    if ri < 0 or ri >= self.model.row_count then
        return -1
    end
    return ri
end

function ChartViewer:toggle_row_done_at(ri)
    if ri < 0 then
        return
    end
    self.model:toggle_row_done(self.state, ri)
    self.chart_canvas:redraw_row(ri)
    self:persist()
    UIManager:setDirty(self, "partial")
end

function ChartViewer:handle_done_column_tap(ges)
    local cx, cy = self:chart_pos_from_tap(ges)
    if not cx then
        return false
    end
    local ri = self:row_index_from_canvas_y(cy)
    if ri < 0 then
        return false
    end
    local stitch_w = self.chart_canvas.stitch_w
    local done_w = self.chart_canvas.done_col_w
    self:guard_tap(function()
        if cx >= stitch_w and cx < stitch_w + done_w then
            self:toggle_row_done_at(ri)
            return
        end
        if cx >= 0 and cx < stitch_w then
            local col = math.floor(cx / self.model.cell_px)
            self.state.selected_row = self.model.row_numbers[ri + 1]
            self.state.selected_stitch = self.model.cols - col
            self:refresh_chart(false)
        end
    end)()
    return true
end

function ChartViewer:update_status()
    local last = self.model.row_numbers[#self.model.row_numbers]
    local stitch = tonumber(self.state.selected_stitch) or self.model.cols
    self.status_text:setText(T(
        _("Row %1 of %2  |  Stitch %3 of %4"),
        self.state.selected_row,
        last,
        stitch,
        self.model.cols
    ))
    UIManager:setDirty(self, "partial")
end

function ChartViewer:persist()
    ChartState.save(self.model.chart_id, self.state)
end

function ChartViewer:update_selection_highlight()
    -- Redraw highlight only: repaint active + previously active rows, then border.
    local sel = self.model:row_index_for_number(self.state.selected_row)
    if self.chart_canvas.last_sel >= 0 and self.chart_canvas.last_sel ~= sel then
        self.chart_canvas:paint_row_to_bb(
            self.chart_canvas._bb,
            self.chart_canvas.last_sel,
            false
        )
    end
    self.chart_canvas:paint_row_to_bb(self.chart_canvas._bb, sel, true)
    self.chart_canvas:draw_grid_lines(self.chart_canvas._bb)
    self.chart_canvas:draw_highlight(self.chart_canvas._bb, sel)
    self.chart_canvas:draw_stitch_highlight(self.chart_canvas._bb, sel)
    self.chart_canvas.last_sel = sel
end

function ChartViewer:refresh_chart(full)
    if full then
        self.chart_canvas:full_draw()
    else
        self:update_selection_highlight()
    end
    self:update_status()
    self:scroll_to_row()
    self:persist()
    UIManager:setDirty(self, "partial")
end

function ChartViewer:step_row(delta)
    local idx = self.model:row_index_for_number(self.state.selected_row)
    idx = idx + delta
    if idx < 0 then
        idx = 0
    end
    if idx >= #self.model.row_numbers then
        idx = #self.model.row_numbers - 1
    end
    self.state.selected_row = self.model.row_numbers[idx + 1]
    self:refresh_chart(false)
end

function ChartViewer:step_stitch(delta)
    local stitch = tonumber(self.state.selected_stitch) or self.model.cols
    stitch = stitch + delta
    if stitch < 1 then stitch = 1 end
    if stitch > self.model.cols then stitch = self.model.cols end
    self.state.selected_stitch = stitch
    self:update_selection_highlight()
    self:update_status()
    self:persist()
    UIManager:setDirty(self, "partial")
end

function ChartViewer:toggle_legend()
    if self.scroll then
        self.scroll:onCloseWidget()
    end
    if self.legend_scroll then
        self.legend_scroll:onCloseWidget()
    end
    if self.chart_canvas then
        self.chart_canvas:free_buffer()
    end
    self.legend_visible = not self.legend_visible
    self:build_ui()
    self:update_status()
    self:scroll_to_row()
    UIManager:setDirty(self, "full")
end

function ChartViewer:set_row_full()
    self:refresh_chart(true)
end

function ChartViewer:scroll_to_row()
    local sel = self.model:row_index_for_number(self.state.selected_row)
    local cell = self.model.cell_px
    local row_top = (self.model.row_count - 1 - sel) * cell
    local pad = math.floor(self.scroll.dimen.h / 2 - cell / 2)
    if pad < 0 then
        pad = 0
    end
    local target = row_top - pad
    if target < 0 then
        target = 0
    end
    local max_scroll = self.chart_canvas.dimen.h - self.scroll.dimen.h
    if max_scroll < 0 then
        max_scroll = 0
    end
    if target > max_scroll then
        target = max_scroll
    end
    self.scroll:setScrolledOffset({ x = 0, y = target })
end

function ChartViewer:show_menu()
    local dialog
    local function close_and(fn)
        UIManager:close(dialog)
        fn()
    end
    dialog = ButtonDialog:new{
        title = _("Chart options"),
        buttons = {
            {
                {
                    text = _("Reset"),
                    callback = function()
                        close_and(function()
                            ChartState.reset(self.model.chart_id)
                            self.state = ChartState.default_state(self.model)
                            self.chart_canvas.state = self.state
                            self:set_row_full()
                        end)
                    end,
                },
            },
            {
                {
                    text = _("Invert row: Off"),
                    callback = function()
                        close_and(function()
                            self.state.invert_parity = "off"
                            self:set_row_full()
                        end)
                    end,
                },
                {
                    text = _("Invert row: Even"),
                    callback = function()
                        close_and(function()
                            self.state.invert_parity = "even"
                            self:set_row_full()
                        end)
                    end,
                },
                {
                    text = _("Invert row: Odd"),
                    callback = function()
                        close_and(function()
                            self.state.invert_parity = "odd"
                            self:set_row_full()
                        end)
                    end,
                },
            },
            {
                {
                    text = _("Toggle row done"),
                    callback = function()
                        close_and(function()
                            local ri = self.model:row_index_for_number(self.state.selected_row)
                            self:toggle_row_done_at(ri)
                        end)
                    end,
                },
            },
            {
                {
                    text = self.legend_visible and _("Hide knitting legend") or _("Show knitting legend beside chart"),
                    callback = function()
                        close_and(function()
                            self:toggle_legend()
                        end)
                    end,
                },
            },
            {
                {
                    text = _("Invert chart"),
                    callback = function()
                        close_and(function()
                            self.state.invert_chart = not self.state.invert_chart
                            self:set_row_full()
                        end)
                    end,
                },
            },
        },
    }
    UIManager:show(dialog)
end

function ChartViewer:onClose()
    self:persist()
    UIManager:close(self)
end

function ChartViewer:onCloseWidget()
    if self.scroll then
        self.scroll:onCloseWidget()
    end
    if self.chart_canvas then
        self.chart_canvas:free_buffer()
    end
end

function ChartViewer.open(file, chart_data)
    local ok, viewer_or_err = pcall(function()
        return ChartViewer:new{
            file = file,
            chart_data = chart_data,
        }
    end)
    if not ok then
        UIManager:show(InfoMessage:new{
            text = T(_("Knitting chart viewer failed:\n%1"), tostring(viewer_or_err)),
        })
        return
    end
    UIManager:show(viewer_or_err)
end

return ChartViewer
