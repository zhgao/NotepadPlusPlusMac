# Notepad++Mac

一个 macOS 原生轻量文本编辑器原型。需要 macOS 13 或更新版本和 Swift 开发工具。

在项目目录运行 `swift run`。支持多标签、新建、打开、保存、另存为、撤销、系统查找及未保存提示。编辑菜单中的高级查找提供当前文档普通/正则查找替换；已通过 AppKit 控件测试，完整应用的人机交互仍待回归。正则语法使用 macOS Foundation 的 ICU 引擎，与 Windows 版不保证完全一致。打开时尝试 UTF-8、UTF-16 和 GB18030；保存保留检测到的编码。编码自动识别并不总是可靠，请先备份重要文件。

应用包声明为文本和源代码文件的备用编辑器，可通过 Finder 的“打开方式”或拖到应用图标来请求打开。已打开的同一路径（包括符号链接）会切换到现有标签，不会重新读取并覆盖未保存的文本。实际 Finder/Launch Services 的完整验证仍待完成。

UTF-8 BOM 和 UTF-16 的字节序会在保存时保留；文件在外部被修改或删除后，覆盖原路径前会提示。“编码”菜单支持转换保存编码，或按指定编码重新读取打开/上次保存时的字节（会提示放弃未保存的更改）；“换行”菜单支持 Windows、Unix 和经典 Mac 换行转换。自动识别有局限，其他编码尚未覆盖。

支持行号、自动换行、跳转到行（⌘L）和全部保存。支持 SQL、Python、JavaScript、JSON 的基础语法着色，可通过“语言”菜单手动选择；打开文件时依据扩展名选择。大于 50 万 UTF-16 单元的文件暂不启用语法着色。

编辑菜单提供复制当前行/所选行（⌘D）和删除当前行/所选行（⇧⌘K），可撤销。

未保存的文本约每两秒写入本机 `~/Library/Application Support/NotepadPlusPlusMac/Recovery/`，可用“文件 → 恢复未保存的备份”手动选取恢复。启动时会提示可发现的异常结束会话；较早版本没有会话锁的备份需手动选择。恢复内容作为未命名文件打开，原文件不会被覆盖。备份为当前用户可读的明文，异常退出后的备份不会自动删除；完整会话及原文件关联恢复仍待实现。短于两秒的最新输入可能尚未备份。

SQL 列值关联高亮参考 [SQL Column Highlighter](https://github.com/zhgao/npp-sql-column-highlighter)：在 INSERT 语句中单击列名高亮每行对应值，双击值反查列名；可在 SQL 菜单关闭。它不是通用 SQL 语法着色。

构建应用包：`bash scripts/package.sh`，生成 `dist/Notepad++Mac.app`。项目独立实现，参考 [Notepad++ 官方项目](https://github.com/notepad-plus-plus/notepad-plus-plus) 的基础编辑功能，并未包含其源码。
