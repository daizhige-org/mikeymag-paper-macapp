# Paper

[仓库主页](../README.md) · [English](features.en.md)

**Paper 是一款源码公开的 macOS 轻量级 PDF 阅读器。** 当前版本安装后不超过 15 MB，响应迅速，运行稳定。

源码：[GitHub · daizhige-org/mikeymag-paper-macapp](https://github.com/daizhige-org/mikeymag-paper-macapp)，fork 自 [mikeymag/Paper](https://github.com/mikeymag/Paper)。安装包见 [Releases](https://github.com/daizhige-org/mikeymag-paper-macapp/releases)，欢迎使用并提出意见。

可同时打开多份 PDF，在顶部切换标签；重启后恢复打开的标签和阅读位置。

![Paper 的阅读界面与两个 PDF 标签][interface]

## 阅读与跳转

鼠标悬停在 **Theorem 1 on page 3** 上约 0.7 秒，即可预览第三页的定理；点击链接跳转。鼠标移到**左下角**，点返回页码可回到原来的页内位置和缩放；移到**右下角**，点页码框输入页码并回车，或用上、下箭头直达首页、末页。

![鼠标停在第一页的定理链接上，显示第三页的预览][link]

## 批注与公式

- **笔**：自由画线、文字下划线，或画矩形、三角形、椭圆和箭头；可调颜色与粗细。
- **荧光笔**：自由涂画或高亮文字，可调颜色、粗细和透明度。**笔和荧光笔**在自由绘制时，停在落笔末端约半秒都能把曲线拉直。
- **橡皮**：可调大小，支持局部擦除和整条擦除；误操作可撤销。

![正文中的文字高亮、蓝色下划线、图形与自由笔迹][markup]

**文本框**：双击进入编辑模式，可直接输入简单的 Markdown 和 TeX 代码。退出编辑模式后，粗体、斜体、列表和数学公式会自动渲染。TeX 支持行内公式 `$...$` 和行间公式 `\[...\]`，行间公式会在文本框内自动水平居中。文本框定型后可拖动，也可调整字号、文字颜色、背景色和透明度。

![英文正文旁的文本框，包含排好版的文字、列表和数学公式][note]

## 套索、OCR 与翻译

**公式 OCR**：用套索工具框选公式，右键点击「识别」。配置外部 OCR API 后，Paper 会自动识别并将 TeX 代码复制到剪贴板。目前支持 **SimpleTeX**，可识别公式或文字与公式混排的内容。套索选区也可作为图片复制或收藏。

![定理正文中的公式被套索选中，显示复制、识别、收藏菜单][ocr]

**翻译**：选中文本，右键点击「翻译」。配置外部翻译 API 后，译文会直接显示在原文旁。目前支持**百度翻译**，上游计划加入其他服务。

![选中的英文证明段落和实际返回的百度译文][translate]

## 搜索、目录与收藏

右上角搜索 `prime route`，**精确**匹配连续词组，**模糊**也可找到 `prime scenic walking route`。点击右栏结果即可跳转，切换标签可沿用同一关键词。左栏可展开 PDF 目录并跳转，也可按文档收藏整页或套索图片。

![左栏的分级目录、收藏与右栏的两种搜索结果][find]

## 纸色与演示

单击左上角文件按钮可调整纸色，支持白色、淡黄、淡绿和黑底白字。**演示模式**可用于全屏展示文档。普通阅读界面可在「笔」选项中开启激光笔；全屏时按 `L` 切换。每段红色轨迹在最后一点画出 1.8 秒后整段消失，不会保存到 PDF。

![阅读器中的纸色预设和浅黄色页面][colors]

## LaTeX 预览

- **普通预览**：打开 LaTeX 编译生成的 PDF。每次编译完成后，Paper 会在原标签页自动刷新，无需实时预览插件。
- **实时预览**：编辑 LuaLaTeX 源码时，无需先保存即可查看更新后的页面；支持源码与 PDF 双向跳转。

**实时预览依赖仍处于高度实验阶段的 rtex，稳定性有限，可能失效，但不影响普通预览。**

安装与配置见 [GitHub 仓库主页](https://github.com/daizhige-org/mikeymag-paper-macapp)。

[interface]: images/interface.jpg
[link]: images/link.jpg
[markup]: images/markup.jpg
[note]: images/note.jpg
[ocr]: images/ocr.jpg
[find]: images/find.jpg
[translate]: images/translate.png
[colors]: images/colors.png
