import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case system, en, zh
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: return L("System")
        case .en: return "English"
        case .zh: return "中文"
        }
    }
}

/// Looks up the Chinese translation of an English UI string when the UI language is Chinese.
func L(_ english: String) -> String {
    guard Localization.isChinese else { return english }
    return Localization.zh[english] ?? english
}

enum Localization {
    static var isChinese: Bool {
        switch Settings.shared.language {
        case .en: return false
        case .zh: return true
        case .system: return Locale.preferredLanguages.first?.hasPrefix("zh") ?? false
        }
    }

    static let zh: [String: String] = [
        "System": "跟随系统", "Language": "语言",
        "General": "通用", "Clicking": "点击", "Scrolling": "滚动",
        "Per App": "按应用", "Ignored Apps": "忽略的应用", "About": "关于", "Search": "搜索",
        "Appearance": "外观", "Theme": "主题", "Label size": "标签大小", "Application": "应用",
        "Launch on login": "登录时启动", "Start Keyrow automatically when you log in.": "登录后自动启动 Keyrow。",
        "Show menubar icon": "显示菜单栏图标",
        "Hide the icon to keep your menu bar tidy. Re-open settings by launching Keyrow again.": "隐藏图标让菜单栏更整洁。再次启动 Keyrow 即可重新打开设置。",
        "Sound Effects": "音效", "Enable sound effects": "启用音效", "Volume": "音量",
        "Accessibility access required": "需要辅助功能权限",
        "Keyrow needs Accessibility permission to read the screen and control the mouse.": "Keyrow 需要辅助功能权限来读取屏幕内容并控制鼠标。",
        "Open System Settings": "打开系统设置", "Original": "原版", "Dark": "深色", "Light": "浅色",
        "Shortcut": "快捷键", "Automatic click": "自动点击",
        "Click as soon as a label is fully typed. When off, press Return to click.": "标签输入完整后立即点击。关闭后需按回车确认。",
        "Chain clicks": "连续点击",
        "Re-activate clicking mode after each click so you can keep clicking without pressing the shortcut again.": "每次点击后自动重新进入点击模式，无需再按快捷键。",
        "Labels": "标签", "Label characters": "标签字符", "Browser labels": "浏览器标签", "Fast": "快速", "Exhaustive": "完整",
        "Fast only labels links, buttons and inputs. Exhaustive also checks every element for a press action, which finds more targets but is slower.": "快速：只标记链接、按钮和输入框。完整：还会检查每个元素是否可按下，能找到更多目标但更慢。",
        "Label position": "标签位置", "Left": "左侧", "Center": "居中", "Above": "上方",
        "Left: at the element's left edge. Center: over the element. Above: floating above the element (clicks still land on the element).": "左侧：贴元素左边缘。居中：盖在元素中心。上方：浮在元素上方（点击仍落在元素上）。",
        "Label opacity": "标签透明度", "Black border": "黑色边框",
        "Modifiers": "修饰键", "Hold a modifier while typing the label:": "输入标签时按住修饰键：",
        "⇧ right click · ⌘ double click · ⌥ middle click · ⌃ move cursor only": "⇧ 右键 · ⌘ 双击 · ⌥ 中键 · ⌃ 仅移动光标",
        "Search shortcut": "搜索快捷键", "Hide labels before search": "搜索前隐藏标签",
        "Only show elements once you start typing a query.": "开始输入后才显示匹配的元素。",
        "Arrow keys": "方向键", "Select": "选区域", "Scroll": "滚动",
        "Select: arrow keys switch between scroll areas. Scroll: arrow keys scroll the active area.": "选区域：方向键在滚动区域间切换。滚动：方向键滚动当前区域。",
        "Show scroll area numbers": "显示滚动区域编号", "Press a number to switch to that scroll area.": "按数字键切换到对应的滚动区域。",
        "Scroll keys": "滚动键", "Four keys for left, down, up, right.": "四个键分别对应左、下、上、右。",
        "Scroll commands": "滚动命令", "d half page down · u half page up · gg top · G bottom · Space page down": "d 下半页 · u 上半页 · gg 顶部 · G 底部 · 空格 下一页",
        "Auto deactivation": "自动退出", "Leave scroll mode when you click the mouse or switch apps.": "点击鼠标或切换应用时退出滚动模式。",
        "Speed": "速度", "Smooth scrolling": "平滑滚动",
        "Scroll continuously while a key is held, with inertia on release. Off = one step per key press. Can be overridden per app.": "按住键持续滚动，松开有惯性。关闭后每按一次滚动一步。可按应用单独设置。",
        "Scroll speed": "滚动速度", "Dash speed": "冲刺速度", "Speed while holding ⇧ with a scroll key.": "按住 ⇧ 加滚动键时的速度。",
        "Per-app overrides": "按应用覆盖设置",
        "Override scrolling and label settings for specific apps. Unset fields inherit the global setting.": "为特定应用单独设置滚动和标签选项。未设置的项沿用全局设置。",
        "No overrides yet.": "还没有覆盖设置。", "Add App…": "添加应用…",
        "Inherit": "沿用", "On": "开", "Off": "关",
        "Ignored Applications": "忽略的应用", "Keyrow shortcuts are disabled while an ignored app is in front.": "被忽略的应用在前台时，Keyrow 快捷键不生效。",
        "Select Apps": "选择应用", "Remove": "移除",
        "Version %@": "版本 %@", "Keyboard-driven clicking and scrolling for macOS.": "用键盘完成点击和滚动的 macOS 工具。",
        "How it works": "使用方法",
        "**Clicking** – press the shortcut, type the label shown next to any element to click it.": "**点击** – 按快捷键，输入元素旁显示的标签即可点击。",
        "**Search** – press the search shortcut, type part of an element's name, press Return.": "**搜索** – 按搜索快捷键，输入元素名称的一部分，回车点击。",
        "**Scrolling** – press the scroll shortcut, then use the scroll keys; numbers switch areas.": "**滚动** – 按滚动快捷键，用滚动键滚动；数字键切换区域。",
        "**Escape** leaves any mode. Pressing the mode's shortcut again also toggles it off.": "**Escape** 退出任意模式。再按一次该模式的快捷键也会退出。",
        "Status": "状态", "Accessibility access": "辅助功能权限", "Granted": "已授权", "Grant…": "授权…",
        "Grant Accessibility Access…": "授予辅助功能权限…", "Settings…": "设置…", "Quit Keyrow": "退出 Keyrow",
        "No clickable elements found": "没有找到可点击的元素", "No scroll areas found": "没有找到滚动区域",
        "Scanning…": "扫描中…", "Type shortcut…": "按下快捷键…", "None": "无", "Clear": "清除",
        "No matches": "没有匹配项", "Search…": "搜索…",
    ]
}
