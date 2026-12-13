import Carbon
import Foundation

// Watches input-source changes. Whenever the input source goes from Doubao to ABC - whether that
// was triggered by a key press or happened automatically - it first selects the target input
// source, then immediately selects ABC again. With the default target (Pinyin - Simplified), the
// next Caps Lock press therefore returns to Pinyin - Simplified instead of Doubao.
//
// Usage: ime-watch [--target ID] [--once] [--gap-ms N] [--log PATH]   watch (default)
//        ime-watch --list                  print enabled input sources as "id<TAB>name"
//        ime-watch --pick [--current ID]   choose the target in a dialog; print "id<TAB>name"
//        ime-watch --check ID              validate ID as the target; print "id<TAB>name"
//
//   --target    input source to select before going back to ABC
//               (default com.apple.inputmethod.SCIM.ITABC)
//   --once      exit after the first handled Doubao -> ABC transition (for testing)
//   --gap-ms    pause between selecting the target and selecting ABC (default 50)
//   --log       log file (default ~/.local/share/doubao-input-auto-revert/ime-watch.log)
//   --current   the target of an existing installation; --pick highlights and pre-selects it

setvbuf(stdout, nil, _IOLBF, 0)

let args = CommandLine.arguments
let env = ProcessInfo.processInfo.environment

let DEFAULT_TARGET = "com.apple.inputmethod.SCIM.ITABC"
let ABC = "com.apple.keylayout.ABC"
func isDoubao(_ sourceID: String) -> Bool { sourceID.contains("doubaoime") }

// LC_ALL forces a language (LC_ALL=zh_CN.UTF-8 or en_US.UTF-8). Otherwise the dialog is Chinese
// whenever Chinese is among the user's languages (the README is Chinese), English for everyone else.
let chinese: Bool = {
    if let forced = env["LC_ALL"]?.lowercased(), !forced.hasPrefix("c") { return forced.hasPrefix("zh") }
    let names = [env["LC_MESSAGES"], env["LANG"]].compactMap { $0 } + Locale.preferredLanguages
    return names.contains { $0.lowercased().hasPrefix("zh") }
}()
func t(_ zh: String, _ en: String) -> String { chinese ? zh : en }

func option(_ name: String, _ fallback: Int) -> Int {
    if let i = args.firstIndex(of: name), i + 1 < args.count, let v = Int(args[i + 1]) { return v }
    return fallback
}
func value(_ name: String) -> String? {
    if let i = args.firstIndex(of: name), i + 1 < args.count { return args[i + 1] }
    return nil
}

struct InputSource {
    let ref: TISInputSource
    let id: String
    let name: String
    let languages: [String]
    let isLayout: Bool  // a keyboard layout such as ABC or Russian, rather than an input method
    let isASCIICapable: Bool
}

func property(_ source: TISInputSource, _ key: CFString) -> AnyObject? {
    guard let p = TISGetInputSourceProperty(source, key) else { return nil }
    return Unmanaged<AnyObject>.fromOpaque(p).takeUnretainedValue()
}

// Enabled input sources that can be picked from the input menu: keyboard layouts and input modes.
func enabledSources() -> [InputSource] {
    let list = TISCreateInputSourceList(nil, false).takeRetainedValue() as! [TISInputSource]
    return list.compactMap { s in
        func flag(_ key: CFString) -> Bool { property(s, key) as? Bool ?? false }
        guard flag(kTISPropertyInputSourceIsEnabled), flag(kTISPropertyInputSourceIsSelectCapable),
              property(s, kTISPropertyInputSourceCategory) as? String == kTISCategoryKeyboardInputSource as String,
              let id = property(s, kTISPropertyInputSourceID) as? String else { return nil }
        return InputSource(
            ref: s,
            id: id,
            name: property(s, kTISPropertyLocalizedName) as? String ?? id,
            languages: property(s, kTISPropertyInputSourceLanguages) as? [String] ?? [],
            isLayout: property(s, kTISPropertyInputSourceType) as? String == kTISTypeKeyboardLayout as String,
            isASCIICapable: flag(kTISPropertyInputSourceIsASCIICapable)
        )
    }
}
func sourceID(_ s: TISInputSource) -> String {
    property(s, kTISPropertyInputSourceID) as? String ?? "?"
}

// Everything in the input menu may be the target, except ABC itself and Doubao. The default comes
// first, then input methods, then keyboard layouts.
func targetCandidates() -> [InputSource] {
    let candidates = enabledSources().filter { $0.id != ABC && !isDoubao($0.id) }
    func rank(_ s: InputSource) -> Int {
        if s.id == DEFAULT_TARGET { return 0 }
        return s.isLayout ? 2 : 1
    }
    return candidates.enumerated().sorted { a, b in
        let (ra, rb) = (rank(a.element), rank(b.element))
        return ra != rb ? ra < rb : a.offset < b.offset
    }.map(\.element)
}

func languageName(_ tag: String) -> String {
    let tag = tag.lowercased()
    switch tag {
    case let x where x.hasPrefix("zh-hans"): return t("简体中文", "Simplified Chinese")
    case let x where x.hasPrefix("zh-hant"): return t("繁体中文", "Traditional Chinese")
    case let x where x.hasPrefix("zh"): return t("中文", "Chinese")
    case let x where x.hasPrefix("ja"): return t("日文", "Japanese")
    case let x where x.hasPrefix("ko"): return t("韩文", "Korean")
    case let x where x.hasPrefix("en"): return t("英文", "English")
    default: return tag
    }
}

// MARK: - Target picker (--pick, --check)

// Lets the user choose the target input source.
// Exit codes: 0 chosen (prints "id<TAB>name"); 1 nothing to choose from; 130 cancelled.
func pickTarget(current: String?) -> Int32 {
    var sources = targetCandidates()
    guard !sources.isEmpty else {
        fputs(t(
            "没有可选的目标输入法：除了 ABC 和豆包，系统里没有启用其他输入法。\n" +
            "请先到「系统设置 → 键盘 → 输入法」添加至少一个输入法（推荐「简体拼音」），再重新运行。",
            "No eligible target: no input source besides ABC and Doubao is enabled.\n" +
            "Add at least one input source under System Settings > Keyboard > Input Sources (Pinyin - Simplified is a good choice), then run this again."
        ) + "\n", stderr)
        return 1
    }
    func preselected() -> Int {
        if let current = current, let i = sources.firstIndex(where: { $0.id == current }) { return i }
        return sources.firstIndex(where: { $0.id == DEFAULT_TARGET }) ?? 0
    }
    guard let term = Terminal.attach() else {
        // Nothing to ask in (a pipe, CI): keep the current target, else use the default.
        let fallback = sources[preselected()]
        fputs(t(
            "没有终端可以显示选择框，沿用 \(fallback.name)。想自己选，请在终端里运行，或用 --target ID 指定。",
            "No terminal to show the picker, so keeping \(fallback.name). Run this from a terminal to choose, or pass --target ID."
        ) + "\n", stderr)
        print("\(fallback.id)\t\(fallback.name)")
        return 0
    }

    var index = preselected()
    var scroll = 0
    var note: String?
    var size = term.size
    var result: Int32?

    term.hideCursor()
    term.setRaw(true)
    term.installSignalCleanup()
    defer { term.setRaw(false); term.showCursor() }

    term.draw(dialog(sources, index, &scroll, current, note, size, term.color))
    while result == nil {
        let key = term.readKey()
        var redraw = false
        if term.size != size {
            size = term.size
            redraw = true
        }
        switch key {
        case .up:
            index = (index + sources.count - 1) % sources.count
            redraw = true
        case .down:
            index = (index + 1) % sources.count
            redraw = true
        case .first:
            redraw = index != 0
            index = 0
        case .last:
            redraw = index != sources.count - 1
            index = sources.count - 1
        case .refresh:
            // Input sources may have been added or removed in System Settings meanwhile.
            let highlighted = sources[index].id
            let refreshed = targetCandidates()
            if refreshed.isEmpty {
                note = t("刷新了，但没有可选的输入法；先到「系统设置 → 键盘 → 输入法」添加一个。",
                         "Refreshed: nothing to choose from. Add an input source under System Settings > Keyboard > Input Sources.")
            } else if refreshed.map(\.id) != sources.map(\.id) {
                sources = refreshed
                index = sources.firstIndex(where: { $0.id == highlighted }) ?? preselected()
                scroll = 0
                note = t("已刷新，现在有 \(sources.count) 个可选。", "Refreshed: \(sources.count) to choose from.")
            } else {
                note = t("已刷新，列表没有变化。", "Refreshed: the list is unchanged.")
            }
            redraw = true
        case .digit(let d) where sources.count > 1 && d <= sources.count:
            index = d - 1
            result = 0
        case .enter:
            result = 0
        case .cancel:
            result = 130
        case .digit, .other, .timeout:
            break
        }
        if redraw && result == nil {
            term.draw(dialog(sources, index, &scroll, current, note, size, term.color))
        }
    }
    term.erase()
    if result == 130 {
        fputs(t("已取消", "cancelled") + "\n", stderr)
        return 130
    }
    print("\(sources[index].id)\t\(sources[index].name)")
    return 0
}

func checkTarget(_ id: String) -> Int32 {
    let sources = targetCandidates()
    guard let source = sources.first(where: { $0.id == id }) else {
        fputs(t(
            "\(id) 不能作为目标输入法：它必须是 ABC 和豆包之外、已经启用的输入法。可选的有：",
            "\(id) cannot be the target: it must be an enabled input source other than ABC and Doubao. Choose one of:"
        ) + "\n", stderr)
        for s in sources { fputs("  \(s.id)\t\(s.name)\n", stderr) }
        return 1
    }
    print("\(source.id)\t\(source.name)")
    return 0
}

// One frame of the dialog. Every line is padded to the full width, so a redraw overwrites it.
func dialog(
    _ sources: [InputSource], _ index: Int, _ scroll: inout Int, _ current: String?,
    _ note: String?, _ size: (rows: Int, columns: Int), _ color: Bool
) -> [String] {
    func styled(_ code: String, _ s: String) -> String { color ? "\u{1b}[\(code)m\(s)\u{1b}[0m" : s }
    let dim: (String) -> String = { styled("2", $0) }
    let bold: (String) -> String = { styled("1", $0) }
    let accent: (String) -> String = { styled("36", $0) }
    let boldAccent: (String) -> String = { styled("1;36", $0) }
    let good: (String) -> String = { styled("32", $0) }
    let warn: (String) -> String = { styled("33", $0) }

    let inner = max(32, min(size.columns, 76)) - 2  // columns between the borders, padding included
    let width = inner - 4  // columns for content
    func line(_ s: String) -> String {
        dim("│") + "  " + s + String(repeating: " ", count: max(0, width - displayWidth(s))) + "  " + dim("│")
    }
    func rule(_ left: String, _ right: String) -> String {
        dim(left + String(repeating: "─", count: inner) + right)
    }
    func paragraph(_ s: String, _ style: (String) -> String = { $0 }) -> [String] {
        wrap(s, width: width).map { line(style($0)) }
    }
    func row(_ i: Int, _ source: InputSource) -> String {
        let isCurrent = current != nil && !current!.isEmpty && source.id == current
        let isDefault = source.id == DEFAULT_TARGET
        var tags: [String] = []
        if isCurrent { tags.append(accent(t("当前", "current"))) }
        if isDefault { tags.append(good(t("默认", "default"))) }
        let badge = tags.isEmpty ? nil : tags.joined(separator: dim(" · "))

        let number = sources.count > 1 ? (i < 9 ? "\(i + 1). " : "   ") : ""
        let selected = i == index
        let prefix = (selected ? boldAccent("❯ ") : "  ") + (selected ? accent(number) : dim(number))
        let name = truncated(source.name, width: max(8, width - displayWidth(prefix) - (badge.map { displayWidth($0) + 2 } ?? 0)))
        var s = prefix + (selected ? bold(name) : name)
        if let badge = badge {
            s += String(repeating: " ", count: max(2, width - displayWidth(s) - displayWidth(badge))) + badge
        }
        return line(s)
    }
    func field(_ label: String, _ value: String, labelWidth: Int) -> String {
        let head = dim(label) + String(repeating: " ", count: labelWidth - displayWidth(label)) + "  "
        return line(head + truncated(value, width: max(8, width - displayWidth(head))))
    }

    var lines: [String] = []
    let title = t("选择目标输入法", "Target input source")
    let count = t("\(sources.count) 个可选", "\(sources.count) available")
    let head = dim("╭─ ") + bold(title) + dim(" "), tail = dim(" " + count + " ─╮")
    if inner + 2 >= displayWidth(head) + displayWidth(tail) + 2 {
        lines.append(head + dim(String(repeating: "─", count: inner + 2 - displayWidth(head) - displayWidth(tail))) + tail)
    } else {
        lines.append(dim("╭─ ") + bold(title) + dim(" " + String(repeating: "─", count: max(1, inner - displayWidth(title) - 3)) + "╮"))
    }
    lines.append(line(""))
    lines += paragraph(t(
        "从豆包输入法切到 ABC 时，监听器会先切到这里选中的输入法，再立刻切回 ABC。这样下次按 Caps Lock / 中英键，回到的就是它，而不是豆包。",
        "When the input source goes from Doubao to ABC, the watcher first switches to the input source chosen here, then straight back to ABC. The next Caps Lock press returns to it instead of Doubao."
    ))
    lines.append(line(""))

    // The list scrolls once it no longer fits the terminal.
    let rows = min(sources.count, 8, max(3, size.rows - lines.count - 13))
    if sources.count <= rows {
        for (i, source) in sources.enumerated() { lines.append(row(i, source)) }
    } else {
        let items = rows - 2  // the first and last row announce what is scrolled out of view
        scroll = min(max(scroll, index - items + 1), index, sources.count - items)
        let above = scroll, below = sources.count - scroll - items
        lines.append(line(above > 0 ? dim("    " + t("↑ 还有 \(above) 个", "↑ \(above) more")) : ""))
        for i in scroll..<(scroll + items) { lines.append(row(i, sources[i])) }
        lines.append(line(below > 0 ? dim("    " + t("↓ 还有 \(below) 个", "↓ \(below) more")) : ""))
    }
    lines.append(line(""))
    lines += paragraph(note ?? t(
        "列表里没有想要的？到「系统设置 → 键盘 → 输入法」添加后按 r 刷新。",
        "Not in the list? Add it under System Settings > Keyboard > Input Sources, then press r."
    ), note == nil ? dim : good)

    let source = sources[index]
    let kind = source.isLayout ? t("键盘布局", "keyboard layout") : t("输入法", "input method")
    let languages = source.languages.prefix(2).map(languageName)
    let labels = [t("名称", "Name"), t("标识", "ID"), t("切换", "Switch")]
    let labelWidth = labels.map(displayWidth).max() ?? 0
    lines.append(rule("├", "┤"))
    lines.append(field(labels[0], bold(source.name) + dim("  " + (languages + [kind]).joined(separator: " · ")), labelWidth: labelWidth))
    lines.append(field(labels[1], dim(source.id), labelWidth: labelWidth))
    lines.append(field(labels[2], "ABC " + accent("⇄") + " " + boldAccent(source.name) + dim(t("  （Caps Lock / 中英键）", "  (Caps Lock)")), labelWidth: labelWidth))
    if source.isASCIICapable {
        lines += paragraph(t(
            "注意：这是直接打出拉丁字母的键盘布局，不是带候选词的输入法。",
            "Note: this is a keyboard layout that types Latin letters directly, not an input method with candidates."
        ), warn)
    }
    lines.append(rule("├", "┤"))
    let hints: [String] = [
        sources.count > 1 ? t("↑/↓ 移动", "↑/↓ move") : nil,
        t("Enter 确认", "Enter confirm"),
        sources.count > 1 ? t("1-\(min(9, sources.count)) 选择", "1-\(min(9, sources.count)) pick") : nil,
        t("r 刷新", "r refresh"),
        t("q 取消", "q cancel"),
    ].compactMap { $0 }
    var hintLines = [""]
    for hint in hints {
        let last = hintLines.count - 1
        let sep = hintLines[last].isEmpty ? "" : "   "
        if !hintLines[last].isEmpty && displayWidth(hintLines[last]) + 3 + displayWidth(hint) > width {
            hintLines.append(hint)
        } else {
            hintLines[last] += sep + hint
        }
    }
    for hl in hintLines { lines.append(line(dim(hl))) }
    lines.append(rule("╰", "╯"))
    return lines
}

private var signalTTY: Int32 = -1
private var signalTermios = termios()

// Just enough terminal control for the picker: raw mode, key presses, window size and colour.
final class Terminal {
    enum Key { case up, down, first, last, enter, cancel, refresh, digit(Int), other, timeout }

    private let fd: Int32
    private var saved = termios()
    private var pending: [UInt8] = []
    private var linesDrawn = 0
    let color: Bool

    // Uses the controlling terminal, so the dialog also works while stdout is captured by $(...).
    // Returns nil when neither stdin nor stderr is a terminal: nothing to ask in, then.
    static func attach() -> Terminal? {
        guard isatty(0) == 1 || isatty(2) == 1 else { return nil }
        let fd = open("/dev/tty", O_RDWR)
        guard fd >= 0 else { return nil }
        return Terminal(fd: fd)
    }
    private init(fd: Int32) {
        self.fd = fd
        color = env["NO_COLOR"] == nil && env["TERM"] != "dumb"
    }
    deinit { close(fd) }

    // Raw mode: keys arrive one byte at a time, unechoed, and Ctrl-C arrives as a byte as well.
    func setRaw(_ on: Bool) {
        var t = termios()
        tcgetattr(fd, &t)
        if on {
            saved = t
            signalTermios = t
            signalTTY = fd
            t.c_iflag &= ~tcflag_t(BRKINT | ICRNL | INPCK | ISTRIP | IXON)
            t.c_oflag &= ~tcflag_t(OPOST)
            t.c_lflag &= ~tcflag_t(ECHO | ICANON | IEXTEN | ISIG)
            t.c_cflag |= tcflag_t(CS8)
            t.c_cc.16 = 0  // VMIN
            t.c_cc.17 = 1  // VTIME: read() gives up after 0.1 s
        } else {
            t = saved
            signalTTY = -1
        }
        tcsetattr(fd, TCSAFLUSH, &t)
    }

    var size: (rows: Int, columns: Int) {
        var ws = winsize()
        _ = ioctl(fd, TIOCGWINSZ, &ws)
        return (ws.ws_row == 0 ? 24 : Int(ws.ws_row), ws.ws_col == 0 ? 80 : Int(ws.ws_col))
    }

    // Replaces the frame drawn before it. One write per frame keeps that from flickering.
    func draw(_ lines: [String]) {
        var out = linesDrawn > 0 ? "\u{1b}[\(linesDrawn)A\r\u{1b}[0J" : ""
        out += lines.joined(separator: "\r\n") + "\r\n"
        send(out)
        linesDrawn = lines.count
    }
    func erase() {
        guard linesDrawn > 0 else { return }
        send("\u{1b}[\(linesDrawn)A\r\u{1b}[0J")
        linesDrawn = 0
    }
    func hideCursor() { send("\u{1b}[?25l") }
    func showCursor() { send("\u{1b}[?25h") }

    // Leaves the terminal as it was when the process is told to quit while the dialog is open.
    func installSignalCleanup() {
        for s in [SIGINT, SIGTERM, SIGHUP] {
            signal(s) { code in
                if signalTTY >= 0 {
                    var original = signalTermios
                    tcsetattr(signalTTY, TCSAFLUSH, &original)
                    let show: [UInt8] = [0x1B, 0x5B, 0x3F, 0x32, 0x35, 0x68]  // \e[?25h
                    show.withUnsafeBytes { _ = Darwin.write(signalTTY, $0.baseAddress!, show.count) }
                    signal(code, SIG_DFL)
                    raise(code)
                }
                _exit(128 + code)
            }
        }
    }

    private func send(_ s: String) {
        let bytes = Array(s.utf8)
        bytes.withUnsafeBytes { _ = Darwin.write(fd, $0.baseAddress!, bytes.count) }
    }

    private func nextByte() -> UInt8? {
        if !pending.isEmpty { return pending.removeFirst() }
        var buffer = [UInt8](repeating: 0, count: 16)
        let n = Darwin.read(fd, &buffer, buffer.count)
        guard n > 0 else { return nil }
        pending = Array(buffer[..<n])
        return pending.removeFirst()
    }

    // Waits up to 0.1 s and answers .timeout when nothing was pressed, so the caller notices a
    // resized terminal.
    func readKey() -> Key {
        guard let b = nextByte() else { return .timeout }
        switch b {
        case 0x0D, 0x0A: return .enter
        case 0x03: return .cancel  // Ctrl-C
        case 0x09: return .down  // Tab
        case 0x1B:
            // Escape on its own cancels; otherwise it starts a sequence such as an arrow key.
            guard let kind = nextByte() else { return .cancel }
            guard kind == 0x5B || kind == 0x4F else { return .other }
            var seq: [UInt8] = []
            while let next = nextByte() {
                seq.append(next)
                if (0x40...0x7E).contains(next) { break }
            }
            switch seq.last {
            case 0x41?, 0x5A?: return .up  // Up, Shift-Tab
            case 0x42?: return .down  // Down
            case 0x48?: return .first  // Home
            case 0x46?: return .last  // End
            case 0x7E?:
                if seq.first == 0x31 || seq.first == 0x37 { return .first }
                if seq.first == 0x34 || seq.first == 0x38 { return .last }
                return .other
            default: return .other
            }
        case 0x6A: return .down  // j
        case 0x6B: return .up  // k
        case 0x67: return .first  // g
        case 0x47: return .last  // G
        case 0x71, 0x51: return .cancel  // q / Q
        case 0x72, 0x52: return .refresh  // r / R
        case 0x31...0x39: return .digit(Int(b) - 0x30)
        default: return .other
        }
    }
}

// Display width of text: East Asian wide characters take two columns, combining marks and ANSI
// style sequences none.
func displayWidth(_ s: String) -> Int {
    plain(s).unicodeScalars.reduce(0) { width, c in
        let category = c.properties.generalCategory
        let zero = category == .nonspacingMark || category == .enclosingMark || category == .format
        return width + (zero ? 0 : (isWide(c) ? 2 : 1))
    }
}
func plain(_ s: String) -> String {
    var out = ""
    var inStyle = false
    for c in s.unicodeScalars {
        if c == "\u{1b}" { inStyle = true }  // the style sequences written here all end in "m"
        else if inStyle { if c == "m" { inStyle = false } }
        else { out.unicodeScalars.append(c) }
    }
    return out
}
func isWide(_ c: Unicode.Scalar) -> Bool {
    switch c.value {
    case 0x1100...0x115F, 0x2E80...0x303E, 0x3041...0x33FF, 0x3400...0x4DBF, 0x4E00...0x9FFF,
         0xA000...0xA4CF, 0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE10...0xFE19, 0xFE30...0xFE6F,
         0xFF00...0xFF60, 0xFFE0...0xFFE6, 0x1F300...0x1FAFF, 0x20000...0x2FFFD, 0x30000...0x3FFFD:
        return true
    default:
        return false
    }
}

// Wraps text to the given display width. Runs of non-space ASCII characters (words with their
// punctuation) stay together; everything else, Chinese characters in particular, may break anywhere.
func wrap(_ text: String, width: Int) -> [String] {
    var lines = [""]
    var word = ""
    func emit(_ piece: String) {
        let last = lines.count - 1
        if !lines[last].isEmpty && displayWidth(lines[last]) + displayWidth(piece) > width {
            lines.append(piece == " " ? "" : piece)
        } else if !(piece == " " && lines[last].isEmpty) {
            lines[last] += piece
        }
    }
    for ch in text {
        if ch.isASCII && !ch.isWhitespace {
            word.append(ch)
            if displayWidth(word) >= width { emit(word); word = "" }
        } else {
            if !word.isEmpty { emit(word); word = "" }
            emit(String(ch))
        }
    }
    if !word.isEmpty { emit(word) }
    return lines
}

// Truncates text to fit within the given display width while keeping ANSI style sequences intact.
func truncated(_ s: String, width: Int) -> String {
    guard displayWidth(s) > width else { return s }
    var out = ""
    var used = 0
    var inStyle = false
    var hadStyle = false
    for ch in s {
        if ch == "\u{1b}" {
            inStyle = true
            hadStyle = true
            out.append(ch)
            continue
        }
        if inStyle {
            out.append(ch)
            if ch == "m" { inStyle = false }
            continue
        }
        let w = displayWidth(String(ch))
        if used + w > max(0, width - 1) { break }
        out.append(ch)
        used += w
    }
    if hadStyle { out += "\u{1b}[0m" }
    return out + "…"
}

// MARK: - Watcher

if args.contains("--list") {
    for s in enabledSources() { print("\(s.id)\t\(s.name)") }
    exit(0)
}
if args.contains("--pick") { exit(pickTarget(current: value("--current"))) }
if let id = value("--check") { exit(checkTarget(id)) }

let runOnce = args.contains("--once")
let targetID = value("--target") ?? DEFAULT_TARGET
let gapMs = option("--gap-ms", 50)
let logPath = value("--log") ?? NSHomeDirectory() + "/.local/share/doubao-input-auto-revert/ime-watch.log"

func log(_ text: String) {
    let df = DateFormatter()
    df.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
    let line = "[\(df.string(from: Date()))] \(text)\n"
    print(line, terminator: "")
    if let h = FileHandle(forWritingAtPath: logPath) {
        h.seekToEndOfFile()
        h.write(line.data(using: .utf8)!)
        h.closeFile()
    } else {
        FileManager.default.createFile(atPath: logPath, contents: line.data(using: .utf8))
    }
}

let sources = enabledSources()
guard let target = sources.first(where: { $0.id == targetID }) else {
    log("target \(targetID) is not an enabled input source; exiting")
    exit(1)
}
guard let abc = sources.first(where: { $0.id == ABC }) else {
    log("ABC (\(ABC)) is not an enabled input source; exiting")
    exit(1)
}

// HIToolbox caches the current input source inside each process and only refreshes it when the
// text-input manager's update reaches this process's main run loop. A loop that just sleeps never
// processes those updates, so the cached value goes stale forever (seen in practice: the watcher
// kept running but logged nothing). Two safeguards:
//   1) wait on the main run loop instead of sleeping, so updates are delivered;
//   2) force a refresh before every read and cross-check against the system preference record.
typealias InvalidateFn = @convention(c) () -> Void
let invalidateSelectedState: InvalidateFn? = dlopen(nil, RTLD_NOW)
    .flatMap { dlsym($0, "_InvalidateAllSelectedInputSourceState") }
    .map { unsafeBitCast($0, to: InvalidateFn.self) }

func rawCurrentID() -> String {
    sourceID(TISCopyCurrentKeyboardInputSource().takeRetainedValue())
}

// The keyboard input source recorded in com.apple.HIToolbox AppleSelectedInputSources.
func prefsSelectedID() -> String? {
    guard let list = CFPreferencesCopyAppValue("AppleSelectedInputSources" as CFString, "com.apple.HIToolbox" as CFString)
        as? [[String: Any]] else { return nil }
    for entry in list {
        if let mode = entry["Input Mode"] as? String { return mode }
        if let layout = entry["KeyboardLayout Name"] as? String { return "com.apple.keylayout." + layout }
    }
    return nil
}

var staleTicks = 0
func currentID() -> String {
    invalidateSelectedState?()
    let now = rawCurrentID()
    // Cross-check the system record. It is written slightly after the real change, so a mismatch
    // is only trusted when it persists for a while; then the cached value is really stuck.
    guard let recorded = prefsSelectedID(), recorded != now else {
        staleTicks = 0
        return now
    }
    staleTicks += 1
    guard staleTicks >= 10 else { return now }
    if staleTicks == 10 {
        log("input-source cache looks stuck (TIS says \(now), system record says \(recorded)); following the system record")
    }
    return recorded
}
func select(_ source: TISInputSource) -> OSStatus {
    TISSelectInputSource(source)
}

// Waits while keeping the main run loop turning, so input-source updates are delivered.
func wait(_ seconds: TimeInterval) {
    RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds))
}

var previous = currentID()
var handling = false
log("watching (start source: \(previous), target: \(targetID))")

func check() {
    let now = currentID()
    guard now != previous else { return }
    let from = previous
    previous = now
    log("change: \(from) -> \(now)\(handling ? " [self]" : "")")
    guard !handling, isDoubao(from), now == ABC else { return }

    handling = true
    defer { handling = false }

    // 1) The target first
    let s1 = select(target.ref)
    let afterTarget = currentID()
    // 2) then straight back to English
    wait(Double(gapMs) / 1000.0)
    let s2 = select(abc.ref)
    previous = currentID()
    log("handled Doubao -> ABC: target(\(s1), now \(afterTarget)) then ABC(\(s2), now \(previous))")
    if runOnce { exit(0) }
}

// Poll the current input source; this catches key-triggered and automatic changes alike.
while true {
    check()
    wait(0.03)
}
