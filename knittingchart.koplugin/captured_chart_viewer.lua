--[[--
Image viewer for charts captured from EPUB/PDF books.

Adds a persistent row tracker, editable legend/glossary, and manual border
adjustment on top of KOReader's normal image zoom/pan controls.
]]

local ImageViewer = require("ui/widget/imageviewer")
local ImageWidget = require("ui/widget/imagewidget")
local ScrollableContainer = require("ui/widget/container/scrollablecontainer")
local TextWidget = require("ui/widget/textwidget")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local Device = require("device")
local Screen = Device.screen
local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
local ButtonDialog = require("ui/widget/buttondialog")
local CenterContainer = require("ui/widget/container/centercontainer")
local Geom = require("ui/geometry")
local InputDialog = require("ui/widget/inputdialog")
local TextViewer = require("ui/widget/textviewer")
local SpinWidget = require("ui/widget/spinwidget")
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local T = require("ffi/util").template

local ChartImageProcessor = require("chart_image_processor")
local CapturedChartState = require("captured_chart_state")

local CapturedChartViewer = ImageViewer:extend{
    source_image = nil,
    source_image_disposable = false,
    crop_rect = nil,
    automatic_crop_rect = nil,
    detection = nil,
    chart_id = nil,
    suggested_rows = 20,
    suggested_legend = "",
    state = nil,
    compact_mode = false,
    reader_ui = nil,
    legend_image_path = nil,
}

local function copy_rect(rect)
    return {
        x = rect.x,
        y = rect.y,
        w = rect.w,
        h = rect.h,
    }
end


local function clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

function CapturedChartViewer:init()
    self.detection = self.detection or ChartImageProcessor.analyze(self.source_image)
    self.automatic_crop_rect = copy_rect(self.detection.rect)
    self.crop_rect = self.crop_rect or copy_rect(self.detection.rect)
    self.state = CapturedChartState.load(
        self.chart_id,
        self.suggested_rows or self.detection.suggested_rows,
        self.suggested_legend
    )
    if self.detection.grid_columns and self.detection.grid_columns > 0 then
        self.state.total_stitches = self.detection.grid_columns
        self.state.current_stitch = clamp(self.state.current_stitch or 1, 1, self.state.total_stitches)
        CapturedChartState.save(self.chart_id, self.state)
    end
    self.legend_visible = false
    self.image = self:renderTrackedImage()
    self.image_disposable = true
    -- Keep row and legend controls visible on first open. Tapping the image
    -- still hides the toolbar temporarily to give more space for zooming.
    self.buttons_visible = true

    ImageViewer.init(self)
    self:replaceToolbar()
    self:update()
end

function CapturedChartViewer:update()
    -- KOReader's base ImageViewer:update() requires button ids "scale" and
    -- "rotate" whenever bottom buttons are visible. Both custom toolbars
    -- normally provide them; hide the toolbar for this refresh if a future
    -- toolbar change accidentally omits either required control.
    local show_buttons = self.buttons_visible
    if show_buttons and self.button_table then
        local scale_button = self.button_table:getButtonById("scale")
        local rotate_button = self.button_table:getButtonById("rotate")
        if not scale_button or not rotate_button then
            self.buttons_visible = false
        end
    end
    ImageViewer.update(self)
    self.buttons_visible = show_buttons
    self:updateRowStatus()
end

function CapturedChartViewer:replaceToolbar()
    -- In compact mode, remove the title/caption area as well as the large
    -- three-row control panel so the chart gets almost the entire screen.
    self.with_title_bar = not self.compact_mode
    if self.button_container then
        self.button_container:free()
    end

    local viewer = self
    local button_width
    local function standard_button(id, text, callback, width, font_size, height)
        return {
            id = id,
            text = text,
            width = width or button_width,
            font_size = font_size,
            height = height,
            callback = callback,
        }
    end

    local buttons
    local status_width = math.floor((self.width - 2 * self.button_padding) * 0.78)
    local menu_width = math.floor((self.width - 2 * self.button_padding) * 0.22)
    local status_font = 12
    local status_height = Screen:scaleBySize(22)
    local function status_text()
        local time_text = os.date("%H:%M")
        local battery_text = ""
        if Device:hasBattery() then
            local ok, capacity = pcall(function()
                return Device:getPowerDevice():getCapacity()
            end)
            if ok and type(capacity) == "number" then
                battery_text = T(_(" · Battery %1%"), math.floor(capacity + 0.5))
            end
        end
        return time_text .. battery_text
    end
    local status_row = {
        standard_button("chart_status", status_text(), function() end,
            status_width, status_font, status_height),
        standard_button("reader_menu", _("Menu"), function()
            self:openReaderMenu()
        end, menu_width, status_font, status_height),
    }

    if self.compact_mode then
        button_width = math.floor((self.width - 2 * self.button_padding) / 9)
        buttons = {
            status_row,
            {
                -- ImageViewer:update() requires these stable IDs.
                standard_button("scale", _("Scale"), function()
                    self.scale_factor = self._scale_to_fit and 1 or 0
                    self._scale_to_fit = not self._scale_to_fit
                    self._center_x_ratio = 0.5
                    self._center_y_ratio = 0.5
                    self:update()
                end),
                standard_button("rotate", _("Rotate"), function()
                    self.rotated = not self.rotated
                    self:update()
                end),
                standard_button("previous", _("‹R"), function()
                    self:stepRow(-1)
                end),
                standard_button("prev_stitch", _("‹S"), function()
                    self:stepStitch(-1)
                end),
                standard_button("row_status", "", function() end),
                standard_button("next_stitch", _("S›"), function()
                    self:stepStitch(1)
                end),
                standard_button("next", _("R›"), function()
                    self:stepRow(1)
                end),
                standard_button("legend", _("Key"), function()
                    self:viewLegend()
                end),
                standard_button("expand", _("More"), function()
                    self.compact_mode = false
                    self:replaceToolbar()
                    self:update()
                end),
            },
        }
    else
        button_width = math.floor((self.width - 2 * self.button_padding) / 3)
        buttons = {
            status_row,
            {
                standard_button("scale", self._scale_to_fit and _("Original size") or _("Scale"), function()
                    self.scale_factor = self._scale_to_fit and 1 or 0
                    self._scale_to_fit = not self._scale_to_fit
                    self._center_x_ratio = 0.5
                    self._center_y_ratio = 0.5
                    self:update()
                end),
                standard_button("rotate", self.rotated and _("No rotation") or _("Rotate"), function()
                    self.rotated = not self.rotated
                    self:update()
                end),
                standard_button("close", _("Close"), function()
                    self:onClose()
                end),
            },
            {
                standard_button("previous", _("Prev row"), function()
                    self:stepRow(-1)
                end, math.floor((self.width - 2 * self.button_padding) / 5)),
                standard_button("prev_stitch", _("‹ Stitch"), function()
                    self:stepStitch(-1)
                end, math.floor((self.width - 2 * self.button_padding) / 5)),
                standard_button("row_status", "", function() end, math.floor((self.width - 2 * self.button_padding) / 5)),
                standard_button("next_stitch", _("Stitch ›"), function()
                    self:stepStitch(1)
                end, math.floor((self.width - 2 * self.button_padding) / 5)),
                standard_button("next", _("Next row"), function()
                    self:stepRow(1)
                end, math.floor((self.width - 2 * self.button_padding) / 5)),
            },
            {
                standard_button("row_done", _("Mark row done"), function()
                    self:toggleRowDone()
                end, math.floor((self.width - 2 * self.button_padding) / 6)),
                standard_button("rows", _("Rows"), function()
                    self:editRowCount()
                end, math.floor((self.width - 2 * self.button_padding) / 6)),
                standard_button("repeats", _("Repeats"), function()
                    self:editRepeatCount()
                end, math.floor((self.width - 2 * self.button_padding) / 6)),
                standard_button("legend", _("Symbols"), function()
                    self:viewLegend()
                end, math.floor((self.width - 2 * self.button_padding) / 6)),
                standard_button("borders", _("Borders"), function()
                    self:showBorderMenu()
                end, math.floor((self.width - 2 * self.button_padding) / 5)),
                standard_button("compact", _("Compact"), function()
                    self.compact_mode = true
                    self:replaceToolbar()
                    self:update()
                end, math.floor((self.width - 2 * self.button_padding) / 5)),
            },
        }
    end

    self.button_table = ButtonTable:new{
        width = self.width - 2 * self.button_padding,
        buttons = buttons,
        zero_sep = true,
        show_parent = self,
    }
    self.button_container = CenterContainer:new{
        dimen = Geom:new{
            w = self.width,
            h = self.button_table:getSize().h,
        },
        self.button_table,
    }
end

function CapturedChartViewer:_clean_image_wg()
    ImageViewer._clean_image_wg(self)
    if self.legend_panel then
        self.legend_panel:free()
        self.legend_panel = nil
    end
end

-- When enabled, reserve a narrow right-hand column for the captured PDF key
-- (or a scrollable symbol catalogue when no screenshot key is available).
function CapturedChartViewer:_new_image_wg()
    if not self.legend_visible then
        return ImageViewer._new_image_wg(self)
    end

    local max_image_h = self.img_container_h
    local max_image_w = self.width
    if self.buttons_visible or self.with_title_bar then
        max_image_h = self.img_container_h - self.image_padding * 2
        max_image_w = self.width - self.image_padding * 2
    end

    local legend_w = math.min(
        Screen:scaleBySize(250),
        math.floor(max_image_w * 0.34)
    )
    local gap = Screen:scaleBySize(6)
    local chart_w = math.max(Screen:scaleBySize(120), max_image_w - legend_w - gap)

    local rotation_angle = 0
    if self.rotated then
        local rotate_clockwise
        if Screen:getWidth() <= Screen:getHeight() then
            rotate_clockwise = G_reader_settings:isTrue("imageviewer_rotation_portrait_invert")
        else
            rotate_clockwise = not G_reader_settings:isTrue("imageviewer_rotation_landscape_invert")
        end
        rotation_angle = rotate_clockwise and 270 or 90
    end

    self._image_wg = ImageWidget:new{
        image = self.image,
        image_disposable = false,
        file_do_cache = false,
        alpha = true,
        width = chart_w,
        height = max_image_h,
        rotation_angle = rotation_angle,
        scale_factor = self.scale_factor,
        center_x_ratio = self._center_x_ratio,
        center_y_ratio = self._center_y_ratio,
    }

    local legend_content
    local legend_file = self.legend_image_path
    local file_ok = false
    if type(legend_file) == "string" and legend_file ~= "" then
        local file = io.open(legend_file, "rb")
        if file then
            file:close()
            file_ok = true
        end
    end
    if file_ok then
        legend_content = ImageWidget:new{
            file = legend_file,
            width = legend_w - Screen:scaleBySize(8),
            height = max_image_h - Screen:scaleBySize(8),
            scale_factor = 0,
            alpha = true,
        }
    else
        local Recognizer = require("pdf_symbol_recognizer")
        local lines = { _("Knitting symbol reference"), "" }
        for _, entry in ipairs(Recognizer.catalog()) do
            if self.state.selected_symbols[entry.id] ~= false then
                table.insert(lines, entry.symbol .. "  " .. entry.name)
                if entry.definition and entry.definition ~= "" then
                    table.insert(lines, "    " .. entry.definition)
                end
            end
        end
        local legend_text = TextWidget:new{
            text = table.concat(lines, "\n"),
            face = Font:getFace("smallinfofont"),
            max_width = legend_w - Screen:scaleBySize(12),
        }
        legend_content = ScrollableContainer:new{
            dimen = Geom:new{ w = legend_w - Screen:scaleBySize(4), h = max_image_h - Screen:scaleBySize(4) },
            show_parent = self,
            legend_text,
        }
    end

    self.legend_panel = FrameContainer:new{
        width = legend_w,
        height = max_image_h,
        padding = Screen:scaleBySize(4),
        bordersize = Screen:scaleBySize(1),
        background = Blitbuffer.COLOR_LIGHT_GRAY,
        legend_content,
    }
    self.image_container = CenterContainer:new{
        dimen = Geom:new{ w = self.width, h = self.img_container_h },
        HorizontalGroup:new{
            align = "center",
            self._image_wg,
            self.legend_panel,
        },
    }
end

function CapturedChartViewer:openReaderMenu()
    if self.reader_ui and self.reader_ui.menu
        and self.reader_ui.menu.onPressMenu then
        self.reader_ui.menu:onPressMenu()
        return true
    end
    return false
end

-- A downward swipe starting at the top edge opens KOReader's normal reader
-- menu as an overlay. Other swipes continue to pan the chart as usual.
function CapturedChartViewer:onSwipe(_, ges)
    if ges.direction == "south" and ges.pos
        and ges.pos.y <= Screen:getHeight() * 0.12 then
        if self:openReaderMenu() then
            return true
        end
    end
    return ImageViewer.onSwipe(self, _, ges)
end

-- ButtonTable callbacks may update/rebuild the image while a tap is still
-- propagating. Never let a tap in the toolbar area fall through to
-- ImageViewer:onTap(), which toggles the toolbar and can make repeated row
-- presses appear to activate a different control.
function CapturedChartViewer:onTap(_, ges)
    if self.buttons_visible and self.button_container then
        local toolbar_height = self.button_container:getSize().h
        if ges.pos.y >= Screen:getHeight() - toolbar_height - Screen:scaleBySize(4) then
            return true
        end
    end
    return ImageViewer.onTap(self, _, ges)
end

function CapturedChartViewer:doneCount()
    local count = 0
    for _, done in pairs(self.state.done_rows or {}) do
        if done then
            count = count + 1
        end
    end
    return count
end

function CapturedChartViewer:updateRowStatus()
    if not self.button_table then
        return
    end
    local status_bar = self.button_table:getButtonById("chart_status")
    if status_bar then
        local time_text = os.date("%H:%M")
        local battery_text = ""
        if Device:hasBattery() then
            local ok, capacity = pcall(function()
                return Device:getPowerDevice():getCapacity()
            end)
            if ok and type(capacity) == "number" then
                battery_text = T(_(" · Battery %1%"), math.floor(capacity + 0.5))
            end
        end
        status_bar:setText(time_text .. battery_text, status_bar.width)
    end
    local status = self.button_table:getButtonById("row_status")
    if status then
        local label
        if self.compact_mode then
            label = T(_("R%1/%2 S%3/%4"),
                self.state.current_row, self.state.total_rows,
                self.state.current_stitch or 1, self.state.total_stitches or 1)
        else
            label = T(_("R%1/%2 · S%3/%4 · Rep %5/%6"),
                self.state.current_row, self.state.total_rows,
                self.state.current_stitch or 1, self.state.total_stitches or 1,
                self.state.current_repeat or 1, self.state.target_repeats or 1)
        end
        status:setText(label, status.width)
    end
    local legend_button = self.button_table:getButtonById("legend")
    if legend_button then
        local legend_label
        if self.compact_mode then
            legend_label = self.legend_visible and _("Hide key") or _("Key")
        else
            legend_label = self.legend_visible and _("Hide legend") or _("Legend")
        end
        legend_button:setText(legend_label, legend_button.width)
    end
    local done_button = self.button_table:getButtonById("row_done")
    if done_button then
        local key = tostring(self.state.current_row)
        done_button:setText(
            self.state.done_rows[key] and _("Undo done") or _("Mark row done"),
            done_button.width
        )
    end
end

function CapturedChartViewer:saveState()
    CapturedChartState.save(self.chart_id, self.state)
end

function CapturedChartViewer:renderTrackedImage()
    local chart_image = ChartImageProcessor.render(
        self.source_image,
        self.crop_rect,
        self.state.total_rows,
        self.state.current_row,
        self.detection,
        self.state.current_stitch,
        self.state.total_stitches
    )

    return chart_image
end

function CapturedChartViewer:refreshTrackedImage()
    local old_image = self.image
    self.image = self:renderTrackedImage()
    self.image_disposable = true
    self:update()
    if old_image and old_image ~= self.source_image and old_image.free then
        old_image:free()
    end
end

function CapturedChartViewer:stepRow(delta)
    self.state.current_row = clamp(
        self.state.current_row + delta,
        1,
        self.state.total_rows
    )
    self.state.current_stitch = 1
    self:saveState()
    self:refreshTrackedImage()
end

function CapturedChartViewer:stepStitch(delta)
    self.state.current_stitch = clamp(
        (self.state.current_stitch or 1) + delta,
        1,
        self.state.total_stitches or 1
    )
    self:saveState()
    self:refreshTrackedImage()
end

function CapturedChartViewer:toggleRowDone()
    local key = tostring(self.state.current_row)
    if self.state.done_rows[key] then
        self.state.done_rows[key] = nil
    else
        self.state.done_rows[key] = true
        if self.state.current_row < self.state.total_rows then
            self.state.current_row = self.state.current_row + 1
            self.state.current_stitch = 1
        elseif self.state.current_repeat < self.state.target_repeats then
            self.state.current_repeat = self.state.current_repeat + 1
            self.state.current_row = 1
            self.state.current_stitch = 1
            self.state.done_rows = {}
        end
    end
    self:saveState()
    self:refreshTrackedImage()
end

function CapturedChartViewer:editRepeatCount()
    UIManager:show(SpinWidget:new{
        title_text = _("Vertical chart repeats"),
        info_text = _("Set how many times to work this chart from bottom to top."),
        value = self.state.target_repeats or 1,
        value_min = 1,
        value_max = 999,
        value_step = 1,
        value_hold_step = 5,
        precision = "%d",
        callback = function(widget)
            self.state.target_repeats = math.max(1, math.floor(widget.value))
            self.state.current_repeat = math.min(
                self.state.current_repeat or 1, self.state.target_repeats
            )
            self:saveState()
            self:updateRowStatus()
        end,
    })
end

function CapturedChartViewer:editRowCount()
    UIManager:show(SpinWidget:new{
        title_text = _("Number of chart rows"),
        info_text = _("Set the number of rows between the chart's top and bottom borders."),
        value = self.state.total_rows,
        value_min = 1,
        value_max = 500,
        value_step = 1,
        value_hold_step = 5,
        precision = "%d",
        callback = function(widget)
            self.state.total_rows = math.max(1, math.floor(widget.value))
            self.state.current_row = clamp(
                self.state.current_row, 1, self.state.total_rows
            )
            for key in pairs(self.state.done_rows) do
                if tonumber(key) and tonumber(key) > self.state.total_rows then
                    self.state.done_rows[key] = nil
                end
            end
            self:saveState()
            self:refreshTrackedImage()
        end,
    })
end

function CapturedChartViewer:viewLegend()
    local Recognizer = require("pdf_symbol_recognizer")
    local catalog = Recognizer.catalog()
    local rows = {}
    local current = {}
    local dialog
    rows[#rows + 1] = {
        {
            text = self.legend_visible and _("Hide legend beside chart") or _("Show legend beside chart"),
            callback = function()
                UIManager:close(dialog)
                self.legend_visible = not self.legend_visible
                self:update()
                self:updateRowStatus()
            end,
        },
    }
    for i, entry in ipairs(catalog) do
        local selected = self.state.selected_symbols[entry.id] ~= false
        local mark = selected and "✓ " or "□ "
        table.insert(current, {
            text = mark .. entry.symbol .. "  " .. entry.name,
            callback = function()
                self.state.selected_symbols[entry.id] = not selected
                self:saveState()
                UIManager:close(dialog)
                self:viewLegend()
            end,
        })
        if #current == 2 then
            rows[#rows + 1] = current
            current = {}
        end
    end
    if #current > 0 then rows[#rows + 1] = current end
    rows[#rows + 1] = {
        { text = _("Show selected symbol key"), callback = function()
            UIManager:close(dialog)
            self:viewSelectedSymbols()
        end },
        { text = _("View PDF key text"), callback = function()
            UIManager:close(dialog)
            self:viewExtractedKey()
        end },
    }
    rows[#rows + 1] = {
        { text = _("Edit pattern key"), callback = function()
            UIManager:close(dialog)
            self:editLegend()
        end },
    }
    dialog = ButtonDialog:new{
        title = _("Select knitting symbols"),
        buttons = rows,
    }
    UIManager:show(dialog)
end

function CapturedChartViewer:viewSelectedSymbols()
    local Recognizer = require("pdf_symbol_recognizer")
    local lines = { _("Selected knitting symbols"), "" }
    local count = 0
    for _, entry in ipairs(Recognizer.catalog()) do
        if self.state.selected_symbols[entry.id] ~= false then
            table.insert(lines, entry.symbol .. "  " .. entry.name)
            if entry.definition and entry.definition ~= "" then
                table.insert(lines, "    " .. entry.definition)
            end
            count = count + 1
        end
    end
    if count == 0 then table.insert(lines, _("No symbols selected.")) end
    local viewer = TextViewer:new{
        title = _("Selected stitch key"),
        text = table.concat(lines, "\n"),
        text_type = "general",
        alignment = "left",
        add_default_buttons = true,
    }
    UIManager:show(viewer)
end

function CapturedChartViewer:viewExtractedKey()
    local Recognizer = require("pdf_symbol_recognizer")
    local lines = {
        _("PDF text extracted from this page (if available):"),
        "",
        self.state.glossary ~= "" and self.state.glossary
            or _("No selectable legend text was found. Scanned PDF keys need manual entries."),
        "",
        _("Long-press a chart cell to see its recognised symbol or assign a correction."),
    }
    local viewer = TextViewer:new{
        title = _("Pattern key"),
        text = table.concat(lines, "\n"),
        text_type = "general",
        alignment = "left",
        add_default_buttons = true,
    }
    UIManager:show(viewer)
end

function CapturedChartViewer:showCellExplanation(row, stitch, kind, confidence)
    local Recognizer = require("pdf_symbol_recognizer")
    local key = tostring(row) .. ":" .. tostring(stitch)
    local override = self.state.cell_overrides[key]
    local entry = override and Recognizer.getCatalogEntry(override)
    local description = entry and (entry.name .. (entry.definition and ("\n" .. entry.definition) or "")) or Recognizer.describe(kind)
    local certainty = math.floor((confidence or 0) * 100 + 0.5)
    local dialog
    dialog = ButtonDialog:new{
        title = T(_("Row %1 · Stitch %2"), row, stitch),
        buttons = {
            {
                { text = description, enabled = false },
            },
            {
                { text = T(_("Recognition confidence: %1%"), certainty), enabled = false },
            },
            {
                { text = _("Assign / correct symbol"), callback = function()
                    UIManager:close(dialog)
                    self:chooseCellSymbol(row, stitch)
                end },
                { text = _("Set tracker here"), callback = function()
                    UIManager:close(dialog)
                    self.state.current_row = row
                    self.state.current_stitch = stitch
                    self:saveState()
                    self:refreshTrackedImage()
                end },
            },
        },
    }
    UIManager:show(dialog)
end

function CapturedChartViewer:chooseCellSymbol(row, stitch)
    local Recognizer = require("pdf_symbol_recognizer")
    local rows, current = {}, {}
    local dialog
    for _, entry in ipairs(Recognizer.catalog()) do
        table.insert(current, {
            text = entry.symbol .. " " .. entry.name,
            callback = function()
                self.state.cell_overrides[tostring(row) .. ":" .. tostring(stitch)] = entry.id
                self:saveState()
                UIManager:close(dialog)
                self:showCellExplanation(row, stitch, "unknown", 1)
            end,
        })
        if #current == 2 then
            rows[#rows + 1] = current
            current = {}
        end
    end
    if #current > 0 then rows[#rows + 1] = current end
    dialog = ButtonDialog:new{
        title = T(_("Assign symbol · Row %1 · Stitch %2"), row, stitch),
        buttons = rows,
    }
    UIManager:show(dialog)
end

-- A stationary long-press opens the cell explanation. A hold that moves
-- continues to use ImageViewer's normal pan gesture, so zoom/pan stays intact.
function CapturedChartViewer:onHold(_, ges)
    self._panning = true
    self._pan_relative_x = ges.pos.x
    self._pan_relative_y = ges.pos.y
    self._hold_start_pos = { x = ges.pos.x, y = ges.pos.y }
    return true
end

function CapturedChartViewer:onHoldRelease(_, ges)
    local start = self._hold_start_pos
    self._hold_start_pos = nil
    if not start then return ImageViewer.onHoldRelease(self, _, ges) end

    local dx, dy = ges.pos.x - start.x, ges.pos.y - start.y
    local threshold = self.pan_threshold or Screen:scaleBySize(12)
    if math.abs(dx) < threshold and math.abs(dy) < threshold then
        self._panning = false
        local dimen = self._image_wg and self._image_wg.dimen
        if not dimen or not dimen.w or not dimen.h or dimen.w <= 0 or dimen.h <= 0 then
            return true
        end
        local sx = (ges.pos.x - dimen.x) / dimen.w
        local sy = (ges.pos.y - dimen.y) / dimen.h
        if sx < 0 or sx > 1 or sy < 0 or sy > 1 then return true end

        local horizontal = self.detection.horizontal_positions or {}
        local vertical = self.detection.vertical_positions or {}
        local rows, cols = #horizontal - 1, #vertical - 1
        if rows < 1 or cols < 1 then return true end

        -- Convert from the displayed cropped image to the source bitmap,
        -- then find the actual grid cell. This excludes the printed margins.
        local image_x = sx * self.crop_rect.w + self.crop_rect.x
        local image_y = sy * self.crop_rect.h + self.crop_rect.y
        local col_index, row_index
        for i = 1, #vertical - 1 do
            if image_x >= vertical[i] and image_x < vertical[i + 1] then
                col_index = i
                break
            end
        end
        for i = 1, #horizontal - 1 do
            if image_y >= horizontal[i] and image_y < horizontal[i + 1] then
                row_index = i
                break
            end
        end
        if not row_index or not col_index then return true end

        -- Charts are conventionally read from bottom to top and right to left.
        local row = rows - row_index + 1
        local stitch = cols - col_index + 1
        local cell = self.detection.symbol_cells
            and self.detection.symbol_cells[row_index]
            and self.detection.symbol_cells[row_index][col_index]
        self:showCellExplanation(row, stitch,
            cell and cell.kind or "unknown",
            cell and cell.confidence or 0)
        return true
    end

    -- Movement while held is a pan, as in the stock ImageViewer.
    self._panning = false
    self:panBy(-dx, -dy)
    return true
end

function CapturedChartViewer:editLegend()
    local dialog
    dialog = InputDialog:new{
        title = _("Chart legend / glossary"),
        description = _(
            "Add the symbols and abbreviations from this pattern. Use one entry per line, for example: ○ = yarn over. This glossary is saved with this chart."
        ),
        input = self.state.glossary or "",
        allow_newline = true,
        fullscreen = true,
        condensed = true,
        add_scroll_buttons = true,
        save_callback = function(content)
            self.state.glossary = content
            self:saveState()
            return true, _("Chart legend saved.")
        end,
    }
    UIManager:show(dialog)
end

function CapturedChartViewer:showBorderMenu()
    local dialog
    local function close_and(callback)
        UIManager:close(dialog)
        callback()
    end
    local function adjust(edge)
        close_and(function()
            self:adjustBorder(edge)
        end)
    end

    dialog = ButtonDialog:new{
        title = _("Adjust chart borders"),
        buttons = {
            {
                {
                    text = _("Move left edge"),
                    callback = function()
                        adjust("left")
                    end,
                },
                {
                    text = _("Move right edge"),
                    callback = function()
                        adjust("right")
                    end,
                },
            },
            {
                {
                    text = _("Move top edge"),
                    callback = function()
                        adjust("top")
                    end,
                },
                {
                    text = _("Move bottom edge"),
                    callback = function()
                        adjust("bottom")
                    end,
                },
            },
            {
                {
                    text = _("Reset automatic borders"),
                    callback = function()
                        close_and(function()
                            self.crop_rect = copy_rect(self.automatic_crop_rect)
                            self:refreshTrackedImage()
                        end)
                    end,
                },
            },
        },
    }
    UIManager:show(dialog)
end

function CapturedChartViewer:adjustBorder(edge)
    local source_width = self.source_image:getWidth()
    local source_height = self.source_image:getHeight()
    local is_horizontal = edge == "left" or edge == "right"
    local dimension = is_horizontal and source_width or source_height
    local current
    local title

    if edge == "left" then
        current = self.crop_rect.x
        title = _("Left edge position")
    elseif edge == "right" then
        current = self.crop_rect.x + self.crop_rect.w
        title = _("Right edge position")
    elseif edge == "top" then
        current = self.crop_rect.y
        title = _("Top edge position")
    else
        current = self.crop_rect.y + self.crop_rect.h
        title = _("Bottom edge position")
    end

    local initial_percent = math.floor(current / dimension * 100 + 0.5)
    UIManager:show(SpinWidget:new{
        title_text = title,
        info_text = _("Move the edge as a percentage of the captured panel."),
        value = clamp(initial_percent, 0, 100),
        value_min = 0,
        value_max = 100,
        value_step = 1,
        value_hold_step = 5,
        precision = "%d",
        unit = "%",
        callback = function(widget)
            local point = math.floor(dimension * widget.value / 100 + 0.5)
            if edge == "left" then
                point = clamp(point, 0, self.crop_rect.x + self.crop_rect.w - 20)
                self.crop_rect.w = self.crop_rect.x + self.crop_rect.w - point
                self.crop_rect.x = point
            elseif edge == "right" then
                point = clamp(point, self.crop_rect.x + 20, source_width)
                self.crop_rect.w = point - self.crop_rect.x
            elseif edge == "top" then
                point = clamp(point, 0, self.crop_rect.y + self.crop_rect.h - 20)
                self.crop_rect.h = self.crop_rect.y + self.crop_rect.h - point
                self.crop_rect.y = point
            else
                point = clamp(point, self.crop_rect.y + 20, source_height)
                self.crop_rect.h = point - self.crop_rect.y
            end
            self:refreshTrackedImage()
        end,
    })
end

function CapturedChartViewer:onCloseWidget()
    ImageViewer.onCloseWidget(self)
    if self.source_image and self.source_image_disposable and self.source_image.free then
        self.source_image:free()
        self.source_image = nil
    end
end

function CapturedChartViewer.open(args)
    local ok, viewer_or_error = pcall(function()
        return CapturedChartViewer:new(args)
    end)
    if not ok then
        local InfoMessage = require("ui/widget/infomessage")
        UIManager:show(InfoMessage:new{
            text = T(_("Could not open captured knitting chart:\n%1"),
                tostring(viewer_or_error)),
        })
        return
    end
    UIManager:show(viewer_or_error)
end

return CapturedChartViewer
