# Keyrow

[English](README.md) | 简体中文

用 Vim 风格的按键操作 Mac。按一下快捷键，按钮、链接、输入框旁边会出现字母标签，输入标签就能点击；
用 `hjkl`、`d`/`u`、`gg`/`G` 滚动任意区域。免费、开源，全程不用碰鼠标。

![Keyrow 演示：按标签点击按钮、用 d / u / gg 滚动、搜索](docs/demo.gif)

<sub>依次是点击模式（输入 `DW` 点击 Reply）、滚动模式（`d`、`u`、`gg`）和搜索模式（输入 `sett` 后回车）。
演示页面是 [docs/demo-page.html](docs/demo-page.html)。</sub>

Keyrow 只做这一件事：不管理窗口，不做全局快捷键守护进程，不改键，也不是启动器。窗口管理请用
[yabai](https://github.com/koekeishiya/yabai)，全局快捷键请用 [skhd](https://github.com/koekeishiya/skhd)，
它们和 Keyrow 互相独立。

## 功能

- **点击模式**：给最前面 App 的可点击元素打上标签，包括窗口内容、菜单栏和菜单栏图标。按住 ⇧ 右键点击，
  ⌘ 双击，⌥ 中键点击，⌃ 只移动鼠标不点击。
- **搜索模式**：输入元素名称的一部分，用 ↑/↓（或 ⌃N/⌃P）选择，回车点击。
- **滚动模式**：可滚动区域会编上号；按住 `hjkl` 平滑滚动（加 ⇧ 加速，松开后有惯性），`d`/`u` 滚半页，
  `gg`/`G` 到顶/到底，空格翻页。数字键、Tab 和方向键切换区域。
  对于不向辅助功能暴露滚动区域的 App（比如微信 4），会把整个窗口当作一个区域来滚；
  App 隐藏了最后一个窗口时（比如微信的 ⌘⇧W），会改为滚动你眼前看到的那个窗口。
- 自动点击、连续点击、三种标签主题，标签大小和字符集可调。
- 浏览器可选快速或完整标注，支持按 App 单独设置和忽略某些 App。
- 开机启动、可选的菜单栏图标、音效，界面支持中文和英文。

## 默认快捷键

| 模式     | 快捷键              |
|----------|---------------------|
| 点击     | ⌃⌥⇧⌘J（Hyper+J）    |
| 搜索     | ⌥K                  |
| 滚动     | ⌥J                  |

快捷键可以在设置里修改，支持只用修饰键的快捷键，也能区分左右，比如只用右 ⌘。Keyrow 不会自己创建 Hyper 键；
如果保留默认的 Hyper+J，请用你现有的改键工具生成 Hyper。

### 用 skhd 触发

运行中的 Keyrow 接受三个命令，每个命令切换对应的模式：

```bash
~/Applications/Keyrow.app/Contents/MacOS/Keyrow --clicking
~/Applications/Keyrow.app/Contents/MacOS/Keyrow --search
~/Applications/Keyrow.app/Contents/MacOS/Keyrow --scrolling
```

例如写在 `~/.config/skhd/skhdrc` 里：

```skhd
ctrl + alt - j : ~/Applications/Keyrow.app/Contents/MacOS/Keyrow --clicking
alt - k : ~/Applications/Keyrow.app/Contents/MacOS/Keyrow --search
alt - j : ~/Applications/Keyrow.app/Contents/MacOS/Keyrow --scrolling
```

## 安装

从 [最新版本](https://github.com/justyura/Keyrow/releases/latest) 下载 `Keyrow.zip`，解压后把 `Keyrow.app`
放到 `~/Applications` 或 `/Applications`。发布包没有经过苹果公证，第一次打开时请右键点 App 选「打开」，
或者运行：

```bash
xattr -dr com.apple.quarantine ~/Applications/Keyrow.app
```

也可以用脚本安装（默认下载最新版本，加 `--build` 则从源码编译）：

```bash
git clone https://github.com/justyura/Keyrow.git && Keyrow/install.sh
```

脚本会安装 `~/Applications/Keyrow.app`、设置开机启动并启动 Keyrow，不会安装 yabai、skhd 或其他工具。

第一次启动时，请在「系统设置 → 隐私与安全性」里给 Keyrow 打开**辅助功能**权限。不需要屏幕录制权限。

## 编译

需要 Xcode 16+ 和 [xcodegen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）。

```bash
make build     # Release 编译
make test      # 不影响系统的逻辑自测
make install   # 编译、复制到 ~/Applications 并启动
```

默认使用 ad-hoc 签名。macOS 的辅助功能权限和签名绑定，所以 ad-hoc 版本每次重新编译后都要重新授权。
想避免这一点，可以用自己的 Apple Development 证书签名：在不受 git 跟踪的 `Local.mk` 里写上团队 ID：

```make
TEAM := ABCDE12345
```

维护者在代码全部提交后运行 `make release VERSION=0.2.0` 发布新版本：它会编译带该版本号的 App
（总是 ad-hoc 签名，不会带上任何证书信息），给 HEAD 打上 `v0.2.0` 标签并推送，再用 gh 发布 zip。

## 目录结构

```
Keyrow/
  App/            入口、命令行参数、AppDelegate、自测
  Core/           设置、快捷键、事件监听、鼠标模拟、标签
  Accessibility/  AXElement 封装和辅助功能树扫描
  Modes/          点击 / 搜索 / 滚动三种模式的状态机
  Overlay/        每个屏幕上透明的标签窗口
  Settings/       SwiftUI 设置窗口
```

## 调试

Keyrow 会把诊断信息（模式激活、扫描耗时、元素数量）写到 `~/Library/Logs/Keyrow.log`。

只读地扫描某个正在运行的 App 的滚动区域：

```bash
~/Applications/Keyrow.app/Contents/MacOS/Keyrow --scan-scroll com.apple.Safari
```

## 暂不支持

- 窗口管理、全局快捷键守护进程、改键和启动器
- 在调度中心（Mission Control）里选窗口
- 强制切换输入法（标签按当前键盘布局匹配）

## 许可证

[MIT](LICENSE)
