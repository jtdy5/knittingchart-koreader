--[[--
Capture chart artwork directly from the book currently open in KOReader.

EPUB: use KOReader's native image-at-position extraction.
PDF: use the same panel detection and page-part rendering used by KOReader's
built-in panel zoom feature.
]]

local ImageViewer = require("ui/widget/imageviewer")
local UIManager = require("ui/uimanager")
local _ = require("gettext")

local BookChartCapture = {}

local function get_title(document)
    local filename = document.file and document.file:match("([^/]+)$")
    return filename or _("Knitting chart")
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

        local draw_ok
        draw_ok, image, rotated = pcall(document.drawPagePart, document, position.page, rect, 0)
        if not draw_ok or not image then
            return nil, _("KOReader could not render that PDF chart region.")
        end

        -- drawPagePart returns a cached page image owned by KOReader.
        image_disposable = false
    else
        local extension = (document.file or ""):match("%.([^%.\/]+)$")
        extension = extension and extension:lower() or ""
        if extension ~= "epub" and extension ~= "epub3" then
            return nil, _("Direct chart capture currently supports EPUB and PDF books.")
        end
        if not document.getImageFromPosition then
            return nil, _("This EPUB reader engine cannot extract images from the page.")
        end

        local ok
        ok, image = pcall(document.getImageFromPosition, document, position, true, true)
        if not ok or not image then
            return nil, _("No embedded image was found there. Tap directly on the knitting chart.")
        end
    end

    local title = get_title(document)
    UIManager:show(ImageViewer:new{
        image = image,
        image_disposable = image_disposable,
        with_title_bar = true,
        fullscreen = true,
        rotated = rotated,
        title_text = title .. " — " .. _("Knitting chart"),
        caption = document.is_pdf
            and _("Captured from the current PDF page. Use the image viewer to zoom and pan.")
            or _("Captured from the current EPUB image. Use the image viewer to zoom and pan."),
    })

    return true
end

return BookChartCapture
