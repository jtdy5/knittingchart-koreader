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

## Development

```bash
python3 scripts/check_plugin_lua.py
```

`tests/bit_unpack_spec.lua` is a smoke test for bit unpacking; run it inside KOReader (or with KOReader’s Lua and `package.path`), not plain system Lua.

## License

MIT — see [LICENSE](./LICENSE).
