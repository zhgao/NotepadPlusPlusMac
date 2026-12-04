# Notepad++Mac

一个 macOS 原生轻量文本编辑器原型。需要 macOS 13 或更新版本和 Swift 开发工具。

在项目目录运行 `swift run`。支持多标签、新建、打开、保存、另存为、撤销、系统查找替换及未保存提示。打开时尝试 UTF-8、UTF-16 和 GB18030；保存保留检测到的编码。编码自动识别并不总是可靠，请先备份重要文件。

当前原型尚未实现行号、语法高亮、会话恢复和手动编码选择。

构建应用包：`bash scripts/package.sh`，生成 `dist/Notepad++Mac.app`。项目独立实现，参考 [Notepad++ 官方项目](https://github.com/notepad-plus-plus/notepad-plus-plus) 的基础编辑功能，并未包含其源码。
