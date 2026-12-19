# Paper

[中文](#中文) · [English](#english)

## 中文

**Paper 是一款 macOS 上的轻量级 PDF 阅读器。**

本项目 fork 自 [mikeymag/Paper](https://github.com/mikeymag/Paper)，由[殆知阁](https://daizhige.org)维护，提供经过 Developer ID 签名和 Apple 公证的安装包。

[功能介绍（中文）](docs/features.zh-CN.md) · [Feature guide (English)](docs/features.en.md)

源码采用 [Paper 非商业源码可见许可证 1.0](LICENSE)：允许 fork 和修改。对外发布衍生版须免费提供完整可构建源码、注明来源，且不得商用或变现。

- **阅读与查找**：多标签、精确与模糊全文搜索、书签、页面收藏、页码跳转与返回、文内链接悬停预览。
- **批注**：笔、荧光笔、橡皮和文本框；支持几何图形、停笔拉直、Markdown 与 TeX 公式、图片粘贴和撤销。
- **套索**：框选区域可复制或收藏为图片。
- **显示与演示**：可调纸张背景、深色反显、全屏翻页与临时激光笔，并恢复上次打开的标签和页内阅读位置。
- **DjVu**：可直接打开 `.djvu` 文件，文字、链接和目录都可用。批注保存为新的 PDF，不改动原文件；暂不支持拆成多个文件的 DjVu。
- **LaTeX**：编译出的 PDF 在原标签自动刷新；VS Code 插件配合 rtex 支持 LuaLaTeX 实时预览和源码双向跳转。

需要 macOS 14 及以上。本仓库的 [Releases](../../releases) 只提供 Apple 芯片版本；Intel Mac 请自行从源码构建，或使用[上游发布的版本](https://github.com/mikeymag/Paper/releases)。另见 [LaTeX 安装说明](Config/VSCodeSync/README.md)。

### LaTeX：预览编译后的 PDF

把 `Paper.app` 拖入「应用程序」。在 VS Code 安装 [LaTeX Workshop](https://marketplace.visualstudio.com/items?itemName=James-Yu.latex-workshop)，按 `⌘⇧P` 运行 **Preferences: Open User Settings (JSON)**，把以下三个设置合并到现有的 `settings.json`：

```jsonc
"latex-workshop.view.pdf.viewer": "external",
"latex-workshop.view.pdf.external.viewer.command": "/usr/bin/open",
"latex-workshop.view.pdf.external.viewer.args": ["-a", "/Applications/Paper.app", "%PDF%"]
```

编译 `.tex` 后，从命令面板选择 **LaTeX Workshop: View LaTeX PDF file in external viewer**，或点击编辑器里的预览按钮。重新编译后，Paper 会在原标签刷新 PDF；有未保存的批注时会暂缓刷新。这个流程支持 XeLaTeX，**不需要 Paper 插件、rtex 或 SyncTeX**。如果 App 装在别处，请修改上面的路径；已有工作区级设置时，也要检查它是否覆盖了这三项。

### LaTeX：实时预览与双向跳转

1. 安装 [Realtime TeX](https://marketplace.visualstudio.com/items?itemName=henryxiaoyang.realtime-tex)，在 VS Code 用 `⌘⇧P` 运行 **Realtime TeX: Install rtex**（也可使用已在 PATH 上的 rtex）。本机需要 TeX Live 2026 或更新版本。
2. 从[上游 Releases](https://github.com/mikeymag/Paper/releases/latest) 下载 **Paper Realtime TeX** 的 `.vsix`，在命令面板运行 **Extensions: Install from VSIX...**，选择下载的文件。升级后若命令未出现，运行 **Developer: Reload Window**。若旧设置 `paperRtex.application` 仍指向开发目录，删掉该设置，或改为 `/Applications/Paper.app`。
3. 打开本地、受信任工作区里的 `.tex`，运行 **Paper: Open Realtime TeX Preview**。Paper 会打开一个 **Live TeX** 标签，支持 LuaLaTeX，编辑不必先保存。移动源码光标时，Paper 会显示对应的闪烁红色光标；在 Paper 的普通阅读模式下双击 **Live TeX** 页内文字，就能跳回 VS Code 的对应源码。

普通编译预览和实时预览是两套独立流程。XeLaTeX 文档请用编译后的 PDF 预览；该模式没有红色光标或双向跳转。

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

### LaTeX: View the compiled PDF

Move `Paper.app` to Applications. Install [LaTeX Workshop](https://marketplace.visualstudio.com/items?itemName=James-Yu.latex-workshop) in VS Code. Press `⌘⇧P`, run **Preferences: Open User Settings (JSON)**, and merge these settings into the existing file:

```jsonc
"latex-workshop.view.pdf.viewer": "external",
"latex-workshop.view.pdf.external.viewer.command": "/usr/bin/open",
"latex-workshop.view.pdf.external.viewer.args": ["-a", "/Applications/Paper.app", "%PDF%"]
```

Build your `.tex` file, then run **LaTeX Workshop: View LaTeX PDF file in external viewer** or use the editor's preview button. Paper refreshes the same tab after each successful rebuild and waits if the tab has unsaved annotations. This works with XeLaTeX and **does not require the Paper extension, rtex, or SyncTeX**. Change the path if Paper is installed elsewhere, and check that workspace settings do not override the three entries.

### LaTeX: Live preview and two-way navigation

1. Install [Realtime TeX](https://marketplace.visualstudio.com/items?itemName=henryxiaoyang.realtime-tex) and run **Realtime TeX: Install rtex** from `⌘⇧P`, or use rtex on PATH. Install TeX Live 2026 or newer locally.
2. Download the **Paper Realtime TeX** `.vsix` from the [upstream releases](https://github.com/mikeymag/Paper/releases/latest) and run **Extensions: Install from VSIX...**. If the command does not appear after upgrading, run **Developer: Reload Window**. Remove any stale `paperRtex.application` setting, or set it to `/Applications/Paper.app`.
3. Open a `.tex` file in a trusted local workspace and run **Paper: Open Realtime TeX Preview**. The **Live TeX** tab in Paper follows LuaLaTeX edits without saving. Moving the source caret moves the blinking red caret in Paper. In reading mode, double-click text in the **Live TeX** tab to jump back to the source.

Live preview is independent of the compiled PDF viewer. XeLaTeX projects use the compiled PDF workflow, without a red caret or two-way navigation.

---

感谢 / Thanks to [mikeymag](https://github.com/mikeymag/Paper), the original author of Paper, to the teams behind PDF Expert, Skim, Notability, KaTeX, djvudec, and Realtime TeX, and to everyone who uses Paper.

[版权与第三方声明 / Copyright and third-party notices](NOTICE.md)
