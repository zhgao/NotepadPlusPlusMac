# Windows Notepad++ 功能对照

阶段目标：以 Windows 版 Notepad++ 为基准，逐项实现并验证 macOS 对应能力；保留 SQL 列值关联高亮。此表是工作清单，不表示已达到完整兼容。

参考：[官方功能说明](https://github.com/notepad-plus-plus/notepad-plus-plus/wiki/Features)、[界面手册](https://github.com/notepad-plus-plus/npp-usermanual/blob/master/content/docs/user-interface.md)、[语言支持](https://github.com/notepad-plus-plus/npp-usermanual/blob/master/content/docs/programing-languages.md)。

| 功能 | 当前状态 | 主要缺口 |
| --- | --- | --- |
| 文档和标签 | 部分 | 已有正常退出的已保存文件会话恢复、未保存备份及可选原文件关联、Finder 文件打开入口和重复路径识别；已有前后标签切换、批量关闭、标签拖动排序及激活/切换时的文件变化检查；仍缺未保存文档的完整自动会话恢复、窗口拖放、持续实时文件监测及 Finder/异常恢复完整验证 |
| 编辑 | 部分 | 已支持复制、删除、上下移动和合并行、多行缩进、全局及按语言缩进设置、关键字和文档词汇补全，以及已保存文件会话中的书签恢复；仍缺多选区、列编辑、更多行操作、语义补全、更完整的书签操作和宏 |
| 查找和替换 | 部分 | 支持当前文档普通/正则查找替换及只读文件夹搜索、文件名通配符过滤和结果跳转；仍缺跨文件替换、更完整过滤规则、结果管理、完整应用人工回归和 Windows 正则完整兼容 |
| 语言和语法 | 部分 | 已有 SQL、Python、JavaScript、JSON、Swift、C、C++、Java、Go 基础着色与语言选择；仍缺更多语言、语法折叠、用户自定义语言和完整词法兼容 |
| 编码与换行 | 部分 | 已支持 UTF-8、UTF-8 BOM、UTF-16 LE/BE、GB18030 的转换和按编码重读，以及 Windows/Unix/Mac 换行转换；仍缺更多编码、检测可靠性与完整端到端往返测试 |
| 视图与外观 | 部分 | 已支持系统/浅色/深色外观、字号缩放及自动换行偏好持久化；仍缺分屏、文档地图、自定义主题和更多界面配置 |
| 项目与工具 | 部分 | 已接入原生打印及 PDF 保存；仍缺文件夹工作区、插件机制、运行命令及比较 |
| 性能与可靠性 | 部分 | 高亮任务已合并，状态栏索引在后台计算；符号链接保存保留链接并检查目标变化。仍需大文件端到端性能、内存控制、异常恢复、保存竞争条件和系统测试 |
| SQL 列值关联高亮 | 部分 | 方言及边界兼容、大文件性能、Windows 插件功能回归 |

“部分”表示仅有原型或有限验证，不能视为与 Windows 版等效。插件涉及 Windows DLL 与 macOS 平台差异，需要设计兼容方案，不能假定直接加载 Windows 插件。
