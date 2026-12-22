# knittingchart-koreader

KOReader plugin for **`.kchart`** and **`*-simple.html`** knitting charts (export from the [knittingchart](https://github.com/mikkvais/knittingchart) converter).

## Requirements

- A Kobo (or other e-reader) with **[KOReader](https://koreader.rocks/)** installed — not the stock Nickel browser alone; the plugin runs inside KOReader.
- Chart files from the **knittingchart** converter (`.kchart` or `*-simple.html`). This repo is the viewer only; it does not convert PDFs.

## Install

Copy the `knittingchart.koplugin` directory to:

`KOBOeReader/.adds/koreader/plugins/knittingchart.koplugin/`

Restart KOReader, then open a chart from the file browser. For HTML, use **Open with → Knitting chart**.

## Charts

```bash
python -m knittingchart convert pattern.pdf -o pattern.kchart --format kchart
```

Copy the `.kchart` file to the device over USB.

## Chart tracking and knitting symbol reference

- The viewer tracks both the active row and the selected stitch. Tap a chart cell to set the current position, or use the previous/next stitch controls.
- The optional side legend provides a compact reference catalogue of common JIS knitting symbols and their meanings. It is opened from **Menu → Show knitting legend beside chart**.
- The symbol catalogue is based on [marnen/knitting_symbols](https://github.com/marnen/knitting_symbols), used under its MIT licence. The source project provides SVG artwork; this plugin's compact legend currently presents readable symbol labels and definitions because KOReader's chart data currently stores filled/empty cells rather than per-cell symbol identifiers.

## Development

```bash
python3 scripts/check_plugin_lua.py
```

`tests/bit_unpack_spec.lua` is a smoke test for bit unpacking; run it inside KOReader (or with KOReader’s Lua and `package.path`), not plain system Lua.

## License

MIT — see [LICENSE](./LICENSE).
