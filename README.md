# knittingchart-koreader

A KOReader plugin for working with knitting charts while reading pattern books.

## Read charts directly from EPUB and PDF books

You no longer need to run the separate Python converter just to open a chart image.

1. Open a knitting pattern book in KOReader.
2. Open the **Knitting chart** entry in the reader's main menu.
3. Choose **Capture chart from this page**.
4. In an EPUB, tap directly on the chart image.
5. In a PDF, tap inside the chart. KOReader's panel detection is used to crop the chart region.
6. The extracted chart opens in KOReader's image viewer, where you can zoom and pan.

To stop capture mode, open **Knitting chart → Cancel chart capture**.

### Current limitations

- EPUB capture works with charts stored as embedded page images. It does not yet convert chart symbols drawn as ordinary text.
- PDF capture uses KOReader's panel detection. It works best when the chart is visually separated from the rest of the page. A chart that fills the entire page or is tightly integrated with surrounding text may not be detected.
- Capture is manual: you choose the chart by tapping it. Automatic chart recognition and row-by-row tracking for captured images are planned follow-up features.
- PDF capture requires normal (non-reflowed) PDF page view.

## Existing chart-file viewer

The plugin also opens **.kchart** and **-simple.html** chart exports. These use the full chart viewer with row highlighting, row completion tracking, and odd/even inversion.

## Install

Copy the knittingchart.koplugin directory to:

    KOBOeReader/.adds/koreader/plugins/knittingchart.koplugin/

Restart KOReader.

## Development

Run the static checks:

    python3 scripts/check_plugin_lua.py

The check is a static source check; the plugin still needs to be exercised on a KOReader device for runtime validation.

## License

MIT — see LICENSE.
