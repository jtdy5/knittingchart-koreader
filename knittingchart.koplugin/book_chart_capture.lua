--[[--
Capture chart artwork directly from the book currently open in KOReader.

EPUB: extract the embedded image at the tapped position.
PDF: use KOReader's panel detection and page-part rendering, then detect
continuous chart borders in the rendered bitmap.
]]

local UIManager = require("ui/uimanager")
local util = require("util")
local _ = require("gettext")

local ChartImageProcessor = require("chart_image_processor")
local CapturedChartViewer = require("captured_chart_viewer")

local BookChartCapture = {}

local function get_title(document)
    local filename = document.file and document.file:match("([^/]+)$")
    return filename or _("Knitting chart")
end

local function extract_pdf_legend(document, page_number)
    if not document.getPageText then
        return ""
    end

    local ok, lines = pcall(document.getPageText, document, page_number)
    if not ok or type(lines) ~= "table" then
        return ""
    end

    local rendered = {}
    local heading_index
    for i, line in ipairs(lines) do
        local words = {}
        for _, word in ipairs(line) do
            if type(word) == "table" and word.word then
                table.insert(words, word.word)
            end
        end
        local text = table.concat(words, " ")
        rendered[i] = text
        local lower = text:lower()
        if not heading_index and (
            lower:find("legend", 1, true)
            or lower:find("symbol key", 1, true)
            or lower:find("chart key", 1, true)
            or lower:find("stitch key", 1, true)
            or lower:find("abbreviations", 1, true)
            or lower:find("symbols", 1, true)
        ) then
            heading_index = i
        end
    end

    if not heading_index then
        return ""
    end

    local extracted = {}
    local last = math.min(#rendered, heading_index + 16)
    for i = heading_index, last do
        local text = rendered[i]
        if text and text ~= "" then
            table.insert(extracted, text)
        end
    end
    return table.concat(extracted, "\n")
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

        local draw_ok
        draw_ok, image, rotated = pcall(document.drawPagePart, document, position.page, rect, 0)
        if not draw_ok or not image then
            return nil, _("KOReader could not render that PDF chart region.")
        end

        -- drawPagePart returns a cached tile owned by KOReader.
        image_disposable = false
        suggested_legend = extract_pdf_legend(document, position.page)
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
        suggested_legend = suggested_legend,
        title_text = get_title(document) .. " — " .. _("Knitting chart"),
        caption = caption,
        with_title_bar = true,
        fullscreen = true,
        rotated = rotated,
    }

    return true
end

return BookChartCapture
