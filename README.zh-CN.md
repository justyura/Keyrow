# Keyrow

[English](README.md) | 简体中文

用 Vim 风格的按键操作 Mac。按一下快捷键，输入按钮或链接旁边的字母就能点击，用 `hjkl` 滚动任意区域。
全局可用，不用鼠标。

![Keyrow 演示](docs/demo.gif)

## 功能

- **点击**（⌃⌥⇧⌘J）：能点的地方都会出现字母标签，输入就点击。按住 ⇧ 右键，⌘ 双击。
- **搜索**（⌥K）：输入按钮名称的一部分，按 1–9 直接点击对应编号的结果（回车点第一个）。
- **滚动**（⌥J）：`hjkl` 滚动，`d`/`u` 翻半页，`gg`/`G` 到顶到底。

快捷键可以在设置里修改。Keyrow 完全在本地运行，不联网。

## 安装

需要 macOS 14 及以上、Apple 芯片的 Mac。

1. 从 [最新版本](https://github.com/justyura/Keyrow/releases/latest) 下载 `Keyrow.dmg`。
2. 打开后把 Keyrow 拖进「应用程序」。
   如果提示「无法验证」，到「系统设置 → 隐私与安全性」里点「仍要打开」（只需一次）。
3. 第一次启动时，在「系统设置 → 隐私与安全性 → 辅助功能」里允许 Keyrow。

从源码编译：`make install`（需要 Xcode 和 `brew install xcodegen`）。

## 许可证

[MIT](LICENSE)
