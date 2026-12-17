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
    -- getTextBoxes() is KOReader's normalized API: it returns lines of word
    -- boxes ({ x0, y0, x1, y1, word }) in native page coordinates. The raw
    -- getPageTextBoxes() result is a MuPDF text-page object, not this shape.
    if not document.getTextBoxes then
        return "", nil
    end

    local ok, lines = pcall(document.getTextBoxes, document, page_number)
    if not ok or type(lines) ~= "table" then
        return "", nil
    end

    local rendered = {}
    local line_boxes = {}
    local heading_index
    for i, line in ipairs(lines) do
        local words = {}
        local box = { x0 = math.huge, y0 = math.huge, x1 = -math.huge, y1 = -math.huge }
        for _, word in ipairs(line) do
            if type(word) == "table" then
                local value = word.word or word.text
                if value then
                    table.insert(words, tostring(value))
                end
                local x0, y0, x1, y1 = word.x0, word.y0, word.x1, word.y1
                if x0 and y0 and x1 and y1 then
                    box.x0 = math.min(box.x0, x0)
                    box.y0 = math.min(box.y0, y0)
                    box.x1 = math.max(box.x1, x1)
                    box.y1 = math.max(box.y1, y1)
                end
            end
        end
        local text = table.concat(words, " ")
        rendered[i] = text
        if box.x0 ~= math.huge then
            line_boxes[i] = box
        end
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
        return "", nil
    end

    local extracted = {}
    local last = math.min(#rendered, heading_index + 30)
    local union = { x0 = math.huge, y0 = math.huge, x1 = -math.huge, y1 = -math.huge }
    for i = heading_index, last do
        local text = rendered[i]
        local lower = (text or ""):lower()
        if lower:find("personal use only", 1, true)
            or lower:find("may not be copied", 1, true) then
            break
        end
        if text and text ~= "" then
            table.insert(extracted, text)
        end
        local box = line_boxes[i]
        if box then
            union.x0 = math.min(union.x0, box.x0)
            union.y0 = math.min(union.y0, box.y0)
            union.x1 = math.max(union.x1, box.x1)
            union.y1 = math.max(union.y1, box.y1)
        end
    end

    local legend_rect
    if union.x0 ~= math.huge and document.getPageBBox then
        local dimensions_ok, bounds = pcall(document.getPageBBox, document, page_number)
        if dimensions_ok and bounds then
            local page_x = bounds.x0 or 0
            local page_y = bounds.y0 or 0
            local page_width = (bounds.x1 or 0) - page_x
            local page_height = (bounds.y1 or 0) - page_y
            if page_width > 0 and page_height > 0 then
                -- Symbol squares sit left of the text descriptions. Capture a
                -- generous left gutter and all rows under the legend heading.
                local left = math.max(page_x, union.x0 - page_width * 0.22)
                local top = math.max(page_y, union.y0 - page_height * 0.015)
                local right = math.min(page_x + page_width, union.x1 + page_width * 0.035)
                local bottom = math.min(page_y + page_height, union.y1 + page_height * 0.045)
                if right > left and bottom > top then
                    legend_rect = { x = left, y = top, w = right - left, h = bottom - top }
                end
            end
        end
    end

    return table.concat(extracted, "\n"), legend_rect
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
    local legend_image_path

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
        local legend_rect
        suggested_legend, legend_rect = extract_pdf_legend(document, position.page)
        if legend_rect then
            local legend_ok, legend_image = pcall(document.drawPagePart, document, position.page, legend_rect, 0)
            if legend_ok and legend_image and legend_image.writePNG then
                local path = require("captured_chart_state").legendImagePath(
                    make_chart_id(document, position, native_rect, image)
                )
                local write_ok = pcall(legend_image.writePNG, legend_image, path)
                local lfs = require("libs/libkoreader-lfs")
                if write_ok and lfs.attributes(path, "mode") == "file" then
                    legend_image_path = path
                end
                -- drawPagePart returns a cached tile owned by KOReader;
                -- do not free its BlitBuffer after writing the PNG.
            end
        end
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
