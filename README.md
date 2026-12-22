# knittingchart-koreader

A KOReader plugin for working with knitting charts while reading pattern books.

## Capture charts directly from EPUB and PDF books

You do not need a separate Python converter to capture an embedded chart image.

1. Open a knitting pattern book in KOReader.
2. Open the reader menu and choose **Capture legend area → Quick Look** to save a screenshot of the currently displayed page and open it immediately in KOReader's image viewer. You can also use **Document settings → Screenshot page → Quick Look**. For a chart you want to track, choose **Capture knitting chart from this page** instead.
3. Choose **Capture chart from this page**.
4. In an EPUB, tap directly on the embedded chart image.
5. In a PDF, tap inside the chart. KOReader's panel detection isolates a chart region, then the plugin looks for continuous horizontal and vertical chart lines to identify the chart's outer borders.
6. The chart opens in the knitting chart viewer.

### Captured chart controls

- **Active row:** The current row is marked with a stronger outline on the chart. Row 1 starts at the bottom, as in conventional knitting charts.
- **Keep chart labels:** Automatic cropping leaves extra margin around the grid to preserve the stitch numbers and row numbers printed outside it.
- **Previous row / Next row:** Move the current-row marker.
- **Mark row done:** Mark the current row complete and automatically advance to the next row. Tap again on a completed row to undo it.
- **Rows:** Set the chart's total row count. The plugin suggests a count when it can identify horizontal grid lines.
- **Manual legend screenshot:** Automatic PDF legend detection has been removed because many stitch symbols are vector drawings rather than searchable text. Navigate to the PDF legend and choose **Capture legend area → Quick Look** from the reader menu. Tap the top-left and bottom-right corners of the complete legend; the selected PDF area, including vector-drawn stitch symbols, opens immediately in a zoomable image viewer. The captured key is also saved for that book and can be shown in a compact draggable window over the knitting chart using its **Legend** button.
- **Compact:** Hide the title/caption and large toolbar, leaving a slim row with row and stitch navigation, combined row/stitch status, and a Legend shortcut. Time and battery percentage are shown in a smaller, low-profile status strip with a compact Reader menu shortcut. Swipe down from the top edge to open KOReader's Reader menu over the chart without closing it.
- **Side-by-side legend:** From **Symbols**, choose **Show legend beside chart** to reserve a narrow panel beside the chart. It displays the manually captured PDF key image when available, or a scrollable reference catalogue with symbol labels and definitions. The panel can be hidden again from the same menu.
- **Borders:** Fine-tune the left, right, top and bottom crop edges, or reset to the automatically detected borders.
- **Progress:** The current row, total rows and completed-row count are saved separately for each captured chart and restored when you capture the same chart again.

The chart viewer retains KOReader's normal image zoom and pan gestures. Tap **Compact** to reduce the controls to a single slim row; tap **More** to restore the full controls. The compact toolbar keeps scale and rotate controls available because KOReader's base image viewer requires them.

### Current limitations

- Manual legend capture uses two taps to select a rectangular area on the PDF page. Both corners must be on the same page. This bypasses text extraction and retains vector-drawn stitch symbols. The image is saved per book and reused in the chart viewer's small draggable floating **Legend** window.
- PDF capture uses KOReader's panel detection first. The border detector then looks for long, continuous horizontal and vertical lines. It works best with charts that have a clear rectangular grid.
- When the outer border cannot be identified confidently, the full panel is kept and the **Borders** controls let you adjust the crop manually.
- Row count is suggested from visible horizontal grid lines, but you can always correct it with **Rows**. The plugin does not yet recognize every stitch symbol or infer row counts from arbitrary chart designs.
- PDF capture requires normal (non-reflowed) PDF page view and a touchscreen.

To cancel capture mode before tapping a chart, open **Knitting chart → Cancel chart capture**.

## Existing .kchart viewer

The plugin also opens .kchart and -simple.html chart exports. These use the full chart viewer with row highlighting, row completion tracking, and odd/even inversion.

## Install

Copy the knittingchart.koplugin directory to:

    KOBOeReader/.adds/koreader/plugins/knittingchart.koplugin/

Restart KOReader.

## Development

Run the static checks:

    python3 scripts/check_plugin_lua.py

The static check does not replace runtime testing on an actual KOReader device.

## License

MIT — see LICENSE.


### PDF symbol reference

The built-in knitting symbol checklist and stitch descriptions include the
Craft Yarn Council's *Knit Chart Symbols* standard:
https://www.craftyarncouncil.com/standards/knit-chart-symbols

The additional Japanese/JIS symbol reference catalogue follows
[marnen/knitting_symbols](https://github.com/marnen/knitting_symbols) and its
MIT licence (Copyright (c) 2017 Marnen Laibow-Koser).

Source: Craft Yarn Council, www.YarnStandards.com. Pattern-specific chart keys
take precedence because publishers may use project-specific symbol variations.
Automatic image matching is best-effort; review uncertain matches before
following a knitting instruction.

