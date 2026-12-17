# knittingchart-koreader

A KOReader plugin for working with knitting charts while reading pattern books.

## Capture charts directly from EPUB and PDF books

You do not need a separate Python converter to capture an embedded chart image.

1. Open a knitting pattern book in KOReader.
2. Open **Knitting chart** in the reader's main menu, or use **Document settings → Capture knitting chart from this page** for quicker access.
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
- **Legend:** View the captured PDF symbol key as an image, preserving stitch-symbol boxes and descriptions. The plugin uses KOReader's normalized `getTextBoxes()` API to locate headings and save a crop including the symbol column. The editable text glossary remains available as a fallback.
- **Compact:** Hide the title/caption and large toolbar, leaving a slim row with Previous, row status, Next and Legend. Time, battery percentage and a Reader menu shortcut remain available in both layouts. Swipe down from the top edge to open KOReader's Reader menu over the chart without closing it.
- **Borders:** Fine-tune the left, right, top and bottom crop edges, or reset to the automatically detected borders.
- **Progress:** The current row, total rows and completed-row count are saved separately for each captured chart and restored when you capture the same chart again.

The chart viewer retains KOReader's normal image zoom and pan gestures. Tap **Compact** to reduce the controls to a single slim row; tap **More** to restore the full controls. The compact toolbar keeps scale and rotate controls available because KOReader's base image viewer requires them.

### Current limitations

- Picture-based glossary capture currently applies to PDF pages with searchable legend headings and word-position data. If a PDF has no usable text layer or no recognizable heading, the image key may not be detected; the text glossary can still be edited manually.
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
