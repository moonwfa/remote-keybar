import Carbon
import CoreGraphics
import Foundation

enum ShortcutTab: String, CaseIterable, Identifiable {
    case ai = "AI与对话"
    case window = "窗口与微信"
    case nav = "导航与单键"

    var id: String { rawValue }

    var shortTitle: String {
        switch self {
        case .ai: return "AI"
        case .window: return "窗"
        case .nav: return "键"
        }
    }

    var compactTitle: String {
        switch self {
        case .ai: return "AI"
        case .window: return "窗口"
        case .nav: return "导航"
        }
    }
}

enum RailSection: String, CaseIterable, Identifiable {
    case core = "常用"
    case ai = "AI"
    case window = "窗口"
    case nav = "导航"

    var id: String { rawValue }
}

enum ShortcutAction {
    case key(keyCode: Int, flags: CGEventFlags)
    case smartScroll(up: Bool)
    case cycleInputSource
    case openWeChat
    case openAntigravity
    case openDownloads
    case captureFullScreenAndPaste
}

struct ShortcutItem: Identifiable {
    let id: String
    let title: String
    let hint: String
    let symbol: String?
    let action: ShortcutAction
    let repeatable: Bool

    init(
        id: String,
        title: String,
        hint: String = "",
        symbol: String? = nil,
        action: ShortcutAction,
        repeatable: Bool = false
    ) {
        self.id = id
        self.title = title
        self.hint = hint
        self.symbol = symbol
        self.action = action
        self.repeatable = repeatable
    }
}

enum ShortcutConfig {
    // 常驻核心编辑区（2×4）
    static let coreEdit: [ShortcutItem] = [
        ShortcutItem(id: "select-all", title: "全选", hint: "⌘A", action: .key(keyCode: kVK_ANSI_A, flags: .maskCommand)),
        ShortcutItem(id: "copy", title: "复制", hint: "⌘C", action: .key(keyCode: kVK_ANSI_C, flags: .maskCommand)),
        ShortcutItem(id: "paste", title: "粘贴", hint: "⌘V", action: .key(keyCode: kVK_ANSI_V, flags: .maskCommand)),
        ShortcutItem(id: "undo", title: "撤销", hint: "⌘Z", action: .key(keyCode: kVK_ANSI_Z, flags: .maskCommand)),
        ShortcutItem(id: "cut", title: "剪切", hint: "⌘X", action: .key(keyCode: kVK_ANSI_X, flags: .maskCommand)),
        ShortcutItem(id: "redo", title: "重做", hint: "⇧⌘Z", action: .key(keyCode: kVK_ANSI_Z, flags: [.maskCommand, .maskShift])),
        ShortcutItem(id: "backspace", title: "删除", hint: "⌫", action: .key(keyCode: kVK_Delete, flags: []), repeatable: true),
        ShortcutItem(id: "return", title: "回车", hint: "↵", action: .key(keyCode: kVK_Return, flags: []))
    ]

    // 常驻快捷翻页区（1×4）
    static let quickPaging: [ShortcutItem] = [
        ShortcutItem(id: "scroll-up", title: "上翻页", symbol: "chevron.up", action: .smartScroll(up: true), repeatable: true),
        ShortcutItem(id: "scroll-down", title: "下翻页", symbol: "chevron.down", action: .smartScroll(up: false), repeatable: true),
        ShortcutItem(id: "scroll-top", title: "到顶", hint: "⌘↑", action: .key(keyCode: kVK_UpArrow, flags: .maskCommand)),
        ShortcutItem(id: "scroll-bottom", title: "到底", hint: "⌘↓", action: .key(keyCode: kVK_DownArrow, flags: .maskCommand))
    ]

    static func items(for tab: ShortcutTab) -> [ShortcutItem] {
        switch tab {
        case .ai:
            return aiItems
        case .window:
            return windowItems
        case .nav:
            return navItems
        }
    }

    static func items(for section: RailSection) -> [ShortcutItem] {
        switch section {
        case .core:
            return coreEdit + quickPaging
        case .ai:
            return aiItems
        case .window:
            return windowItems
        case .nav:
            return navItems
        }
    }

    // Tab 1: AI与对话（3×4）
    static let aiItems: [ShortcutItem] = [
        ShortcutItem(id: "new-chat", title: "新建对话", hint: "⌘N", action: .key(keyCode: kVK_ANSI_N, flags: .maskCommand)),
        ShortcutItem(id: "send-chat", title: "发送", hint: "⌘↵", action: .key(keyCode: kVK_Return, flags: .maskCommand)),
        ShortcutItem(id: "newline", title: "换行", hint: "⇧↵", action: .key(keyCode: kVK_Return, flags: .maskShift)),
        ShortcutItem(id: "escape", title: "停止", hint: "Esc", action: .key(keyCode: kVK_Escape, flags: [])),
        ShortcutItem(id: "capture-paste", title: "截屏贴图", symbol: "camera.viewfinder", action: .captureFullScreenAndPaste),
        ShortcutItem(id: "ctrl-c", title: "终端中断", hint: "⌃C", action: .key(keyCode: kVK_ANSI_C, flags: .maskControl)),
        ShortcutItem(id: "cmd-k", title: "快捷命令", hint: "⌘K", action: .key(keyCode: kVK_ANSI_K, flags: .maskCommand)),
        ShortcutItem(id: "find", title: "页内搜索", hint: "⌘F", action: .key(keyCode: kVK_ANSI_F, flags: .maskCommand)),
        ShortcutItem(id: "quick-open", title: "找文件", hint: "⌘P", action: .key(keyCode: kVK_ANSI_P, flags: .maskCommand)),
        ShortcutItem(id: "sidebar", title: "侧边栏", hint: "⌘B", action: .key(keyCode: kVK_ANSI_B, flags: .maskCommand)),
        ShortcutItem(id: "next-tab", title: "切标签", hint: "⌃Tab", action: .key(keyCode: kVK_Tab, flags: .maskControl)),
        ShortcutItem(id: "paste-plain", title: "纯文本贴", hint: "⌥⇧⌘V", action: .key(keyCode: kVK_ANSI_V, flags: [.maskCommand, .maskShift, .maskAlternate]))
    ]

    // Tab 2: 窗口与微信（3×4）
    static let windowItems: [ShortcutItem] = [
        ShortcutItem(id: "switch-app", title: "切应用", hint: "⌘Tab", action: .key(keyCode: kVK_Tab, flags: .maskCommand)),
        ShortcutItem(id: "switch-win", title: "同软切窗", hint: "⌘`", action: .key(keyCode: kVK_ANSI_Grave, flags: .maskCommand)),
        ShortcutItem(id: "close-tab", title: "关标签", hint: "⌘W", action: .key(keyCode: kVK_ANSI_W, flags: .maskCommand)),
        ShortcutItem(id: "new-tab", title: "新标签", hint: "⌘T", action: .key(keyCode: kVK_ANSI_T, flags: .maskCommand)),
        ShortcutItem(id: "save", title: "保存", hint: "⌘S", action: .key(keyCode: kVK_ANSI_S, flags: .maskCommand)),
        ShortcutItem(id: "refresh", title: "刷新", hint: "⌘R", action: .key(keyCode: kVK_ANSI_R, flags: .maskCommand)),
        ShortcutItem(id: "screenshot", title: "截图复制", hint: "⌃⇧⌘4", action: .key(keyCode: kVK_ANSI_4, flags: [.maskCommand, .maskShift, .maskControl])),
        ShortcutItem(id: "input-source", title: "中/英", symbol: "globe", action: .cycleInputSource),
        ShortcutItem(id: "open-wechat", title: "微信", symbol: "message", action: .openWeChat),
        ShortcutItem(id: "open-antigravity", title: "反重力", symbol: "sparkles", action: .openAntigravity),
        ShortcutItem(id: "open-downloads", title: "下载目录", symbol: "folder", action: .openDownloads),
        ShortcutItem(id: "spotlight", title: "聚焦", hint: "⌘Space", action: .key(keyCode: kVK_Space, flags: .maskCommand))
    ]

    // Tab 3: 导航与单键（3×4）
    static let navItems: [ShortcutItem] = [
        ShortcutItem(id: "arrow-left", title: "←", action: .key(keyCode: kVK_LeftArrow, flags: []), repeatable: true),
        ShortcutItem(id: "arrow-up", title: "↑", action: .key(keyCode: kVK_UpArrow, flags: []), repeatable: true),
        ShortcutItem(id: "arrow-down", title: "↓", action: .key(keyCode: kVK_DownArrow, flags: []), repeatable: true),
        ShortcutItem(id: "arrow-right", title: "→", action: .key(keyCode: kVK_RightArrow, flags: []), repeatable: true),
        ShortcutItem(id: "page-up", title: "PgUp", action: .key(keyCode: kVK_PageUp, flags: []), repeatable: true),
        ShortcutItem(id: "page-down", title: "PgDn", action: .key(keyCode: kVK_PageDown, flags: []), repeatable: true),
        ShortcutItem(id: "home", title: "Home", action: .key(keyCode: kVK_Home, flags: [])),
        ShortcutItem(id: "end", title: "End", action: .key(keyCode: kVK_End, flags: [])),
        ShortcutItem(id: "tab", title: "Tab", hint: "⇥", action: .key(keyCode: kVK_Tab, flags: [])),
        ShortcutItem(id: "forward-del", title: "向后删", hint: "⌦", action: .key(keyCode: kVK_ForwardDelete, flags: []), repeatable: true),
        ShortcutItem(id: "space", title: "空格预览", hint: "Space", action: .key(keyCode: kVK_Space, flags: [])),
        ShortcutItem(id: "fullscreen", title: "全屏", hint: "⌃⌘F", action: .key(keyCode: kVK_ANSI_F, flags: [.maskCommand, .maskControl]))
    ]
}
