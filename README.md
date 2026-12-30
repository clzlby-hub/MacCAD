# MacCAD

原生 macOS SwiftUI 轻量级 CAD（`.dwg` / `.dxf`）离线看图与检查工具，遵循 Apple macOS Human Interface Guidelines（`NavigationSplitView` + 原生 `.inspector` + `PDFKit` 矢量视口），底层驱动纯 Rust 引擎 [`maiyulao-cad`](https://github.com/daugf2527/maiyulao-cad)。

## 核心特性
- **原生苹果架构**：纯 SwiftUI + AppKit + PDFKit，零 Electron / 零第三方 Swift 依赖。
- **离线直开 `.dwg` / `.dxf`**：支持双击图纸、拖放文件或直接打开整个项目文件夹连续切图。
- **无损矢量缩放**：支持暗黑（AutoCAD 经典黑底）/ 彩色 / 黑白三种主题一键切换、自动图框识别与多图框分页、坐标网格叠加。
- **右侧原生检查器（`⌥⌘I`）**：
  - **图层**：按实体数量排序、搜索图层、点击单图层隔离显示；
  - **文本**：实时搜索图纸内文字/零件号并一键复制；
  - **信息**：格式版本、图元统计、布局切换及字体诊断提示。
- **一键导出**：支持导出矢量 PDF、高清 PNG、SVG，或直接用系统「预览」打开。

## 云端编译与下载
推送代码或触发 GitHub Actions (`Build MacCAD (macOS)`) 后，云端 `macos-15` Runner 会自动编译并打包 `MacCAD.dmg` 与 `MacCAD-macOS-arm64.zip`（同时自动尝试内置 `maiyulao-cad` 引擎；若未内置则自动读取本机 `~/.local/bin/maiyulao-cad`）。

> 首次打开未公证的开源构建版本时，如 macOS 提示无法验证开发者，可在「系统设置 → 隐私与安全性」点击「仍要打开」，或在终端运行：`xattr -cr /Applications/MacCAD.app`。
