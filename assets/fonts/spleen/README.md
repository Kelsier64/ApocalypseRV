# Spleen

`spleen_8x16.png` and `spleen_5x8.png` hold the printable ASCII glyphs of Spleen 2.3.0, copyright 2018-2026 Frederic Cambus, distributed under the BSD 2-Clause license in [LICENSE](LICENSE). The [title screen](../../../docs/systems/title.md) draws its terminal with them, and `RVTerminalTheme.bitmap()` makes a font of the larger one for the HUD. One sheet of 16 glyphs per row starting at the space.

Source: [spleen-2.3.0.tar.gz](https://github.com/fcambus/spleen/releases/download/2.3.0/spleen-2.3.0.tar.gz), SHA-256 `7b5729aaa8378e9987eccdb98c644180a875dcc22ee7258d8be3791238b87a02`.

To rebuild the sheets, unpack the release and run `uv run art_source/title_screen/make_font.py <release folder>`.
