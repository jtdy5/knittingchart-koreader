local DocumentRegistry = require("document/documentregistry")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local util = require("util")
local _ = require("gettext")
local T = require("ffi/util").template

local ChartLoader = require("chart_loader")

local KnittingChart = WidgetContainer:extend{
    name = "knittingchart",
    fullname = _("Knitting chart"),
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
