# Paper

[中文](README.md#中文) · [English](#english)

## English

**Paper is a lightweight PDF reader for macOS.**

This project is a fork of [mikeymag/Paper](https://github.com/mikeymag/Paper), maintained by [Daizhige](https://daizhige.org), which provides builds signed with a Developer ID and notarized by Apple.

[Feature guide (English)](docs/features.en.md) · [功能介绍（中文）](docs/features.zh-CN.md)

Source: [Paper Noncommercial Source-Available License 1.0](LICENSE). Forks and modifications are welcome; distributed derivatives must be free, provide complete buildable source, credit Paper, and not be used commercially or monetized.

- **Read and navigate:** tabs, exact and fuzzy full-text search, outlines, page favorites, page jumps and backtracking, and hover previews for internal links.
- **Annotate:** pen, highlighter, eraser, and text boxes with shapes, pause-to-straighten strokes, Markdown, TeX formulas, image paste, and undo.
- **Capture:** copy or save a lasso selection as an image.
- **View and present:** adjustable page colors, dark inversion, full-screen slides with a temporary laser pointer, and restoration of tabs and within-page reading positions.
- **DjVu:** open `.djvu` files with their text, links, and outline. Annotations are saved to a new PDF and the original file is left unchanged. Books split into several DjVu files are not supported yet.
- **LaTeX:** refresh compiled PDFs in place, or use the VS Code extension with rtex for live LuaLaTeX previews and two-way source navigation.

Requires macOS 14 or later. The [Releases](../../releases) in this repository are for Apple silicon only; on an Intel Mac, build from source or use the [upstream releases](https://github.com/mikeymag/Paper/releases). See also the [LaTeX setup guide](Config/VSCodeSync/README.md).

For the two independent VS Code workflows, see [compiled PDF preview](README.md#latex-view-the-compiled-pdf) and [live preview and two-way navigation](README.md#latex-live-preview-and-two-way-navigation).

---

Thanks to [mikeymag](https://github.com/mikeymag/Paper), the original author of Paper, to the teams behind PDF Expert, Skim, Notability, KaTeX, djvudec, and Realtime TeX, and to everyone who uses Paper.

[Copyright and third-party notices](NOTICE.md)
