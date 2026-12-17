local DocumentRegistry = require("document/documentregistry")
local Device = require("device")
local Screen = Device.screen
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local ImageViewer = require("ui/widget/imageviewer")
local util = require("util")
local _ = require("gettext")
local T = require("ffi/util").template

local ChartLoader = require("chart_loader")
local BookChartCapture = require("book_chart_capture")

local KnittingChart = WidgetContainer:extend{
    name = "knittingchart",
    fullname = _("Knitting chart"),
    capture_mode = false,
    capture_zone_registered = false,
    legend_screenshot_mode = false,
    legend_screenshot_first = nil,
}

function KnittingChart:init()
    DocumentRegistry:addAuxProvider({
        provider_name = self.fullname,
        provider = self.name,
        order = 45,
        disable_file = false,
        disable_type = false,
    })

    DocumentRegistry.filetype_provider["kchart"] = true

    local providers = G_reader_settings:readSetting("provider") or {}
    if not providers["kchart"] then
        providers["kchart"] = self.name
        G_reader_settings:saveSetting("provider", providers)
    end

    -- Menu registration is done after ReaderUI has initialized its menu.
    self.ui:registerPostInitCallback(function()
        if self.ui.menu then
            self.ui.menu:registerToMainMenu(self)
        end
    end)
end

function KnittingChart:onReaderReady()
    -- This is a touch workflow. Avoid registering an inactive zone on
    -- devices without a touchscreen.
    if not Device:isTouchDevice() or self.capture_zone_registered then
        return
    end

    self.ui:registerTouchZones({
        {
            id = "knittingchart_book_capture",
            ges = "tap",
            screen_zone = {
                ratio_x = 0,
                ratio_y = 0,
                ratio_w = 1,
                ratio_h = 1,
            },
            overrides = {
                "tap_forward",
                "tap_backward",
                "readerhighlight_tap",
            },
            handler = function(ges)
                return self:onCaptureTap(ges)
            end,
        },
    })
    self.capture_zone_registered = true
end

function KnittingChart:startLegendScreenshot()
    if not self.ui or not self.ui.document or not self.ui.document.is_pdf then
        UIManager:show(InfoMessage:new{
            text = _("Open a PDF page containing the chart legend first."),
        })
        return
    end
    if not self.ui.document.drawPagePart or not self.ui.view
        or not self.ui.view.screenToPageTransform then
        UIManager:show(InfoMessage:new{
            text = _("This PDF view cannot capture a selected page area."),
        })
        return
    end
    self.capture_mode = false
    self.legend_screenshot_mode = true
    self.legend_screenshot_first = nil
    UIManager:show(InfoMessage:new{
        text = _("Capture the complete chart key manually. Tap the top-left corner of the legend, then tap its bottom-right corner. The selected area will open immediately in Quick Look."),
    })
end

function KnittingChart:onLegendScreenshotTap(gesture)
    local position = self.ui.view:screenToPageTransform(gesture.pos)
    if not position then
        UIManager:show(InfoMessage:new{
            text = _("Tap inside the PDF page."),
        })
        return true
    end

    if not self.legend_screenshot_first then
        self.legend_screenshot_first = position
        UIManager:show(InfoMessage:new{
            text = _("Top-left corner saved. Now tap the bottom-right corner of the complete legend."),
        })
        return true
    end

    local first = self.legend_screenshot_first
    self.legend_screenshot_first = nil
    self.legend_screenshot_mode = false
    -- The reader's pull-down menu can briefly remain over the PDF after the
    -- menu action is selected. Wait for it to disappear before rendering the
    -- selected legend region, so the captured key is not obscured.
    UIManager:show(InfoMessage:new{
        text = _("Waiting briefly for the reader menu to close before capturing the legend…"),
    })
    UIManager:scheduleIn(2, function()
        local ok, err = BookChartCapture.openManualLegendScreenshot(
            self.ui, first, position
        )
        if not ok then
            UIManager:show(InfoMessage:new{
                text = T(_("Could not capture legend area:\n%1"), err or _("Unknown error")),
            })
        end
    end)
    return true
end

function KnittingChart:addToMainMenu(menu_items)
    local extension = self.ui and self.ui.document
        and util.getFileNameSuffix(self.ui.document.file):lower() or ""
    local supported = extension == "pdf" or extension == "epub" or extension == "epub3"
    local function capture_label()
        return self.capture_mode
            and _("Cancel knitting chart capture")
            or _("Capture knitting chart from this page")
    end
    local function capture_callback()
        if self.capture_mode then
            self.capture_mode = false
            UIManager:show(InfoMessage:new{
                text = _("Chart capture cancelled."),
            })
        else
            self:startCapture()
        end
    end

    menu_items.knittingchart = {
        text_func = capture_label,
        enabled_func = function()
            return supported
        end,
        callback = capture_callback,
    }

    local function screenshot_callback()
        self:startLegendScreenshot()
    end
    menu_items.knittingchart_screenshot = {
        text = _("Capture legend area → Quick Look"),
        enabled_func = function()
            return self.ui and self.ui.document ~= nil
        end,
        callback = screenshot_callback,
    }

    -- Also expose capture in Document settings, close to the typography and
    -- font-size controls, so the feature is quicker to reach while reading.
    local document_settings = menu_items.document_settings
    if document_settings and document_settings.sub_item_table then
        table.insert(document_settings.sub_item_table, 1, {
            text_func = capture_label,
            enabled_func = function()
                return supported
            end,
            callback = capture_callback,
        })
        table.insert(document_settings.sub_item_table, 2, {
            text = _("Capture legend area → Quick Look"),
            enabled_func = function()
                return self.ui and self.ui.document ~= nil
            end,
            callback = screenshot_callback,
        })
    end
end

function KnittingChart:startCapture()
    if not self.ui or not self.ui.document then
        return
    end

    local extension = util.getFileNameSuffix(self.ui.document.file):lower()
    if extension ~= "pdf" and extension ~= "epub" and extension ~= "epub3" then
        UIManager:show(InfoMessage:new{
            text = _("Open an EPUB or PDF book to capture a knitting chart."),
        })
        return
    end

    if not Device:isTouchDevice() then
        UIManager:show(InfoMessage:new{
            text = _("Chart capture currently requires a touchscreen."),
        })
        return
    end

    self.capture_mode = true
    local instructions
    if self.ui.document.is_pdf then
        instructions = _(
            "Chart capture is ready. Tap inside the knitting chart on this PDF page. KOReader will try to isolate its panel. If the chart cannot be isolated, move to another page or try a different point."
        )
    else
        instructions = _(
            "Chart capture is ready. Tap directly on the knitting chart image in this EPUB."
        )
    end
    UIManager:show(InfoMessage:new{
        text = instructions .. "\n\n" .. _("Open the Knitting chart menu again to cancel."),
    })
end

function KnittingChart:onCaptureTap(gesture)
    if self.legend_screenshot_mode then
        return self:onLegendScreenshotTap(gesture)
    end
    if not self.capture_mode then
        return false
    end

    local ok, err = BookChartCapture.capture(self.ui, gesture)
    if ok then
        self.capture_mode = false
        return true
    end

    UIManager:show(InfoMessage:new{
        text = T(_("Could not capture chart:\n%1"), err or _("Unknown error")),
    })
    return true
end

function KnittingChart:isFileTypeSupported(file)
    local ext = util.getFileNameSuffix(file):lower()
    if ext == "kchart" then
        return true
    end
    if ext == "html" or ext == "htm" then
        local f = io.open(file, "rb")
        if not f then
            return false
        end
        local head = f:read(16384) or ""
        f:close()
        return ChartLoader.looks_like_knitting_html(head)
    end
    return false
end

function KnittingChart:openFile(file)
    local data, err = ChartLoader.load(file)
    if not data then
        UIManager:show(InfoMessage:new{
            text = T(_("Could not load knitting chart:\n%1"), err or "unknown error"),
        })
        return
    end
    local ok, ChartViewer = pcall(require, "chart_viewer")
    if not ok then
        UIManager:show(InfoMessage:new{
            text = T(_("Knitting chart viewer failed to load:\n%1"), ChartViewer),
        })
        return
    end
    ChartViewer.open(file, data)
end

return KnittingChart
