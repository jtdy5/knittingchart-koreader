--[[--
Capture chart artwork directly from the book currently open in KOReader.

EPUB: extract the embedded image at the tapped position.
PDF: use KOReader's panel detection and page-part rendering, then detect
continuous chart borders in the rendered bitmap.
]]

local UIManager = require("ui/uimanager")
local util = require("util")
local _ = require("gettext")
local T = require("ffi/util").template

local ChartImageProcessor = require("chart_image_processor")
local CapturedChartViewer = require("captured_chart_viewer")

local BookChartCapture = {}

local function document_legend_setting_key(document)
    local value = document.file or "book"
    local hash = 5381
    for i = 1, #value do
        hash = (hash * 33 + value:byte(i)) % 4294967296
    end
    return "knittingchart_legend_" .. string.format("%08x", hash)
end


local function get_title(document)
    local filename = document.file and document.file:match("([^/]+)$")
    return filename or _("Knitting chart")
end

-- Extract selectable PDF text when the engine exposes text boxes. Vector
-- symbols remain image-based, but printed legend descriptions/abbreviations
-- can often be recovered from the same page.
local function extract_pdf_page_text(document, page)
    if not document.getPageTextBoxes then return "" end
    local ok, data = pcall(document.getPageTextBoxes, document, page)
    if not ok or not data then return "" end
    local chunks, seen = {}, {}
    local function walk(value, depth)
        if depth > 8 then return end
        if type(value) == "string" then
            local trimmed = value:gsub("^%s+", ""):gsub("%s+$", "")
            if #trimmed > 1 and not seen[trimmed] then
                seen[trimmed] = true
                table.insert(chunks, trimmed)
            end
        elseif type(value) == "table" then
            for key, child in pairs(value) do
                if type(child) == "string" and
                    (key == "text" or key == "content" or key == "str" or type(key) == "number") then
                    walk(child, depth + 1)
                elseif type(child) == "table" then
                    walk(child, depth + 1)
                end
            end
        end
    end
    walk(data, 0)
    return table.concat(chunks, "\\n")
end



local function make_chart_id(document, position, rect, image)
    local parts = {
        document.file or "book",
        tostring(position.page or 0),
    }
    if rect then
        local x = rect.x0 or rect.x or 0
        local y = rect.y0 or rect.y or 0
        local width = rect.w or ((rect.x1 or x) - x)
        local height = rect.h or ((rect.y1 or y) - y)
        table.insert(parts, tostring(math.floor(x)))
        table.insert(parts, tostring(math.floor(y)))
        table.insert(parts, tostring(math.floor(width)))
        table.insert(parts, tostring(math.floor(height)))
    else
        local width = image:getWidth()
        local height = image:getHeight()
        table.insert(parts, tostring(width) .. "x" .. tostring(height))
        -- A small image fingerprint keeps separate EPUB chart images on the
        -- same page from sharing progress, while remaining stable on retaps.
        for yi = 0, 7 do
            for xi = 0, 7 do
                local x = math.floor((width - 1) * xi / 7)
                local y = math.floor((height - 1) * yi / 7)
                local gray = image:getPixel(x, y):getColor8().a
                table.insert(parts, tostring(gray))
            end
        end
    end
    return table.concat(parts, "|")
end

-- Manually capture a rectangular PDF page area with two taps. This is
-- independent of text extraction, so vector-drawn stitch symbols are kept.
function BookChartCapture.openManualLegendScreenshot(ui, first, second)
    if not ui or not ui.document or not ui.document.drawPagePart then
        return nil, _("The current document cannot render a selected page area.")
    end
    if first.page ~= second.page then
        return nil, _("Both corners must be on the same PDF page. Please try again.")
    end

    local document = ui.document
    local x1, x2 = math.min(first.x, second.x), math.max(first.x, second.x)
    local y1, y2 = math.min(first.y, second.y), math.max(first.y, second.y)
    local width, height = x2 - x1, y2 - y1
    if width < 24 or height < 24 then
        return nil, _("The selected area is too small. Select the full legend with two farther-apart taps.")
    end

    if document.getNativePageDimensions then
        local ok, dims = pcall(document.getNativePageDimensions, document, first.page)
        if ok and dims then
            x1 = math.max(0, x1)
            y1 = math.max(0, y1)
            x2 = math.min(dims.w or x2, x2)
            y2 = math.min(dims.h or y2, y2)
            width, height = x2 - x1, y2 - y1
        end
    end

    local render_ok, image, rotated = pcall(
        document.drawPagePart,
        document,
        first.page,
        { x = x1, y = y1, w = width, h = height },
        first.rotation or 0
    )
    if not render_ok or not image then
        return nil, _("KOReader could not render the selected legend area.")
    end

    local screenshot_dir = ui.screenshot and ui.screenshot:getScreenshotDir()
    if not screenshot_dir then
        return nil, _("KOReader's screenshot folder is unavailable.")
    end
    util.makePath(screenshot_dir)
    local filename = os.date(screenshot_dir
        .. "/KnittingLegend_%Y-%m-%d_%H%M%S.png")
    local save_ok, save_err = pcall(image.writePNG, image, filename)
    if not save_ok then
        return nil, T(_("Could not save the selected legend image: %1"),
            tostring(save_err))
    end
    local saved = io.open(filename, "rb")
    if not saved then
        return nil, _("The legend image was not saved. Please try selecting a slightly smaller area.")
    end
    saved:close()
    G_reader_settings:saveSetting(
        document_legend_setting_key(document),
        filename
    )

    local ImageViewer = require("ui/widget/imageviewer")
    local viewer_ok, viewer = pcall(function()
        return ImageViewer:new{
            file = filename,
            modal = true,
            fullscreen = true,
            with_title_bar = true,
            title_text = _("Captured chart legend"),
            buttons_visible = true,
            rotated = rotated,
        }
    end)
    if not viewer_ok then
        return nil, tostring(viewer)
    end
    UIManager:show(viewer)
    return true
end

function BookChartCapture.capture(ui, gesture)
    if not ui or not ui.document or not gesture or not gesture.pos then
        return nil, _("No document position was selected.")
    end

    local document = ui.document
    local view = ui.view
    if not view or not view.screenToPageTransform then
        return nil, _("The current reader view cannot provide page coordinates.")
    end

    local position = view:screenToPageTransform(gesture.pos)
    if not position then
        return nil, _("Tap inside the page, then try again.")
    end

    local image
    local rotated = false
    local image_disposable = true
    local native_rect
    local suggested_legend = ""
    local legend_image_path = G_reader_settings:readSetting(
        document_legend_setting_key(document)
    )

    if document.is_pdf then
        if not ui.paging then
            return nil, _(
                "PDF chart capture needs the normal page view. Turn off PDF reflow and try again."
            )
        end
        if not document.getPanelFromPage or not document.drawPagePart then
            return nil, _("This KOReader PDF engine does not support chart-region capture.")
        end

        local ok, rect = pcall(document.getPanelFromPage, document, position.page, position)
        if not ok or not rect then
            return nil, _(
                "I could not isolate a chart at that point. Tap inside the chart itself. Some full-page charts may need manual crop support."
            )
        end
        native_rect = rect

        -- KOReader's panel detector often returns only the chart grid itself.
        -- Extend the render region to the right and bottom so printed row and
        -- stitch numbers outside the grid remain in the captured bitmap.
        if document.getNativePageDimensions then
            local dims_ok, dimensions = pcall(
                document.getNativePageDimensions, document, position.page
            )
            if dims_ok and dimensions and dimensions.w and dimensions.h then
                local page_w, page_h = dimensions.w, dimensions.h
                local x = rect.x or rect.x0 or 0
                local y = rect.y or rect.y0 or 0
                local w = rect.w or ((rect.x1 or x) - x)
                local h = rect.h or ((rect.y1 or y) - y)
                -- Keep just enough of the outside margin for the printed
                -- row/stitch labels. A 9% page-width extension can reach the
                -- next chart column on multi-chart PDF pages.
                local right = math.min(page_w, x + w + page_w * 0.035)
                local bottom = math.min(page_h, y + h + page_h * 0.04)
                local left = math.max(0, x - page_w * 0.025)
                local top = math.max(0, y - page_h * 0.02)
                rect = { x = left, y = top, w = right - left, h = bottom - top }
            end
        end

        local draw_ok
        draw_ok, image, rotated = pcall(document.drawPagePart, document, position.page, rect, 0)
        if not draw_ok or not image then
            return nil, _("KOReader could not render that PDF chart region.")
        end

        -- drawPagePart returns a cached tile owned by KOReader.
        image_disposable = false
        -- Extract the printed legend text when the PDF has a text layer.
        -- Scanned/image-only keys will remain empty and require corrections
        -- through the symbol catalogue.

    else
        local extension = util.getFileNameSuffix(document.file):lower()
        if extension ~= "epub" and extension ~= "epub3" then
            return nil, _("Direct chart capture currently supports EPUB and PDF books.")
        end
        if not document.getImageFromPosition then
            return nil, _("This EPUB reader engine cannot extract images from the page.")
        end

        local ok
        ok, image = pcall(document.getImageFromPosition, document, position, false, true)
        if not ok or not image then
            return nil, _("No embedded image was found there. Tap directly on the knitting chart.")
        end
    end

    local valid_image = pcall(function()
        return image:getWidth(), image:getHeight()
    end)
    if not valid_image then
        if image_disposable and type(image) == "table" and image.free then
            image:free()
        end
        return nil, _(
            "The item at this position is not a directly readable image. Embedded raster chart images are supported."
        )
    end

    local analyzed, detection = pcall(ChartImageProcessor.analyze, image)
    if not analyzed or type(detection) ~= "table" then
        if image_disposable and image.free then
            image:free()
        end
        return nil, _("The chart image could not be analyzed.")
    end

    local caption
    if detection.detected then
        caption = _(
            "Chart border found automatically. The active knitting row is outlined. Use Borders to fine-tune the crop."
        )
    else
        caption = _(
            "No clear outer border was found automatically. The full detected panel is shown; use Borders to adjust it."
        )
    end

    CapturedChartViewer.open{
        source_image = image,
        source_image_disposable = image_disposable,
        detection = detection,
        crop_rect = detection.rect,
        chart_id = make_chart_id(document, position, native_rect, image),
        suggested_rows = detection.suggested_rows or 20,
        suggested_legend = document.is_pdf
            and extract_pdf_page_text(document, position.page) or suggested_legend,
        legend_image_path = legend_image_path,
        reader_ui = ui,
        title_text = get_title(document) .. " — " .. _("Knitting chart"),
        caption = caption,
        with_title_bar = true,
        fullscreen = true,
        rotated = rotated,
    }

    return true
end

return BookChartCapture
