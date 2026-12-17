--[[--
Image viewer for charts captured from EPUB/PDF books.

Adds a persistent row tracker, editable legend/glossary, and manual border
adjustment on top of KOReader's normal image zoom/pan controls.
]]

local ImageViewer = require("ui/widget/imageviewer")
local Device = require("device")
local Screen = Device.screen
local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
local ButtonDialog = require("ui/widget/buttondialog")
local CenterContainer = require("ui/widget/container/centercontainer")
local Geom = require("ui/geometry")
local InputDialog = require("ui/widget/inputdialog")
local TextViewer = require("ui/widget/textviewer")
local FloatingLegend = require("floating_legend")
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
}

local function copy_rect(rect)
    return {
        x = rect.x,
        y = rect.y,
        w = rect.w,
        h = rect.h,
    }
end

-- Build one image containing the chart and its captured symbol legend. This
-- lets KOReader keep one zoom/pan surface, so both panes remain together while
-- knitting. The original PNG is kept on disk; only this display buffer is
-- temporary.
local function composeChartAndLegend(chart_image, legend_path)
    if not legend_path then
        return chart_image
    end
    local lfs = require("libs/libkoreader-lfs")
    if lfs.attributes(legend_path, "mode") ~= "file" then
        return chart_image
    end

    local RenderImage = require("ui/renderimage")
    local ok, legend_image = pcall(RenderImage.renderImageFile, RenderImage, legend_path, false)
    if not ok or not legend_image then
        return chart_image
    end

    local chart_width = chart_image:getWidth()
    local chart_height = chart_image:getHeight()
    local legend_width = legend_image:getWidth()
    local legend_height = legend_image:getHeight()
    if chart_width < 1 or chart_height < 1 or legend_width < 1 or legend_height < 1 then
        if legend_image.free then legend_image:free() end
        return chart_image
    end

    -- Reserve a substantial side panel, but keep the knitting chart larger.
    -- The complete composite is zoomable/pannable with ImageViewer.
    local max_legend_width = math.max(120, math.floor(chart_width * 0.78))
    local max_legend_height = math.max(120, math.floor(chart_height * 0.94))
    local factor = math.min(
        max_legend_width / legend_width,
        max_legend_height / legend_height,
        1
    )

    local panel = legend_image
    local scaled_panel = nil
    if factor < 1 then
        local scaled_width = math.max(1, math.floor(legend_width * factor + 0.5))
        local scaled_height = math.max(1, math.floor(legend_height * factor + 0.5))
        local scale_ok, scaled = pcall(legend_image.scale, legend_image, scaled_width, scaled_height)
        if scale_ok and scaled then
            panel = scaled
            scaled_panel = scaled
        end
    end

    local gap = math.max(12, math.floor(chart_width * 0.025))
    local total_width = chart_width + gap + panel:getWidth()
    local total_height = math.max(chart_height, panel:getHeight())
    local composite = Blitbuffer.new(total_width, total_height, chart_image:getType())
    composite:paintRect(0, 0, total_width, total_height, Blitbuffer.COLOR_WHITE)
    composite:blitFrom(
        chart_image,
        0, math.floor((total_height - chart_height) / 2),
        0, 0, chart_width, chart_height
    )
    composite:paintRect(chart_width, 0, gap, total_height, Blitbuffer.COLOR_WHITE)
    composite:blitFrom(
        panel,
        chart_width + gap, math.floor((total_height - panel:getHeight()) / 2),
        0, 0, panel:getWidth(), panel:getHeight()
    )

    if scaled_panel and scaled_panel.free then scaled_panel:free() end
    if legend_image.free then legend_image:free() end
    return composite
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
    if self.legend_image_path then
        self.state.legend_image = self.legend_image_path
        CapturedChartState.save(self.chart_id, self.state)
    end

    self.legend_visible = false
    self.floating_legend = nil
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
        button_width = math.floor((self.width - 2 * self.button_padding) / 7)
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
                standard_button("previous", _("‹"), function()
                    self:stepRow(-1)
                end),
                standard_button("row_status", "", function() end),
                standard_button("next", _("›"), function()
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
                standard_button("previous", _("Previous row"), function()
                    self:stepRow(-1)
                end),
                standard_button("row_status", "", function() end),
                standard_button("next", _("Next row"), function()
                    self:stepRow(1)
                end),
            },
            {
                standard_button("row_done", _("Mark row done"), function()
                    self:toggleRowDone()
                end, math.floor((self.width - 2 * self.button_padding) / 5)),
                standard_button("rows", _("Rows"), function()
                    self:editRowCount()
                end, math.floor((self.width - 2 * self.button_padding) / 5)),
                standard_button("legend", _("Legend"), function()
                    self:viewLegend()
                end, math.floor((self.width - 2 * self.button_padding) / 5)),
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
            label = T(_("%1/%2"), self.state.current_row, self.state.total_rows)
        else
            label = T(_("Row %1 / %2 · %3 done"), self.state.current_row,
                self.state.total_rows, self:doneCount())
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
        self.detection
    )
    if self.legend_visible and self.state.legend_image then
        local composite = composeChartAndLegend(chart_image, self.state.legend_image)
        if composite ~= chart_image and chart_image.free then
            chart_image:free()
        end
        return composite
    end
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
        end
    end
    self:saveState()
    self:refreshTrackedImage()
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
    local image_path = self.state.legend_image
    if image_path then
        local lfs = require("libs/libkoreader-lfs")
        if lfs.attributes(image_path, "mode") == "file" then
            if self.floating_legend then
                UIManager:close(self.floating_legend)
                self.floating_legend = nil
            else
                self.floating_legend = FloatingLegend:new{
                    file = image_path,
                    on_close = function()
                        self.floating_legend = nil
                        self:updateRowStatus()
                    end,
                }
                UIManager:show(self.floating_legend)
            end
            self.legend_visible = self.floating_legend ~= nil
            self:updateRowStatus()
            return
        end
    end

    local text = self.state.glossary or ""
    if text == "" then
        text = _(
            "No chart legend was detected automatically. Use Edit glossary to enter the symbols and meanings from the pattern."
        )
    end

    local viewer
    viewer = TextViewer:new{
        title = _("Chart legend / glossary"),
        text = text,
        text_type = "general",
        alignment = "left",
        buttons_table = {
            {
                {
                    text = _("Edit glossary"),
                    callback = function()
                        UIManager:close(viewer)
                        self:editLegend()
                    end,
                },
            },
        },
        add_default_buttons = true,
    }
    UIManager:show(viewer)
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
    if self.floating_legend then
        UIManager:close(self.floating_legend)
        self.floating_legend = nil
    end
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
