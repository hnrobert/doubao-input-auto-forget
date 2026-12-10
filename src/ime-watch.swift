import Carbon
import Foundation

// Watches input-source changes. Whenever the input source goes from Doubao to ABC - whether that
// was triggered by a key press or happened automatically - it first selects the system Simplified
// Chinese input source (Pinyin - Simplified), then immediately selects ABC again.
//
// Usage: ime-watch [--once] [--gap-ms N] [--log PATH]
//   --once     exit after the first handled Doubao -> ABC transition (for testing)
//   --gap-ms   pause between selecting Chinese and selecting ABC (default 50)

setvbuf(stdout, nil, _IOLBF, 0)

let args = CommandLine.arguments
let runOnce = args.contains("--once")
func option(_ name: String, _ fallback: Int) -> Int {
    if let i = args.firstIndex(of: name), i + 1 < args.count, let v = Int(args[i + 1]) { return v }
    return fallback
}
let gapMs = option("--gap-ms", 50)
let logPath: String = {
    if let i = args.firstIndex(of: "--log"), i + 1 < args.count { return args[i + 1] }
    return NSHomeDirectory() + "/.local/share/doubao-input-auto-revert/ime-watch.log"
}()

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

func sourceList() -> [TISInputSource] {
    TISCreateInputSourceList(nil, false).takeRetainedValue() as! [TISInputSource]
}
func id(_ s: TISInputSource) -> String {
    guard let p = TISGetInputSourceProperty(s, kTISPropertyInputSourceID) else { return "?" }
    return Unmanaged<CFString>.fromOpaque(p).takeUnretainedValue() as String
}
func enabledFlag(_ s: TISInputSource) -> Bool {
    guard let p = TISGetInputSourceProperty(s, kTISPropertyInputSourceIsEnabled) else { return false }
    return Unmanaged<CFBoolean>.fromOpaque(p).takeUnretainedValue() == kCFBooleanTrue
}

let SCIM = "com.apple.inputmethod.SCIM.ITABC"
let ABC = "com.apple.keylayout.ABC"
func isDoubao(_ sourceID: String) -> Bool { sourceID.contains("doubaoime") }

let sources = sourceList().filter { enabledFlag($0) }
guard let scim = sources.first(where: { id($0) == SCIM }) else {
    log("Pinyin - Simplified (\(SCIM)) is not an enabled input source; exiting")
    exit(1)
}
guard let abc = sources.first(where: { id($0) == ABC }) else {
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
    id(TISCopyCurrentKeyboardInputSource().takeRetainedValue())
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
log("watching (start source: \(previous))")

func check() {
    let now = currentID()
    guard now != previous else { return }
    let from = previous
    previous = now
    log("change: \(from) -> \(now)\(handling ? " [self]" : "")")
    guard !handling, isDoubao(from), now == ABC else { return }

    handling = true
    defer { handling = false }

    // 1) Chinese first
    let s1 = select(scim)
    let afterChinese = currentID()
    // 2) then straight back to English
    wait(Double(gapMs) / 1000.0)
    let s2 = select(abc)
    previous = currentID()
    log("handled Doubao -> ABC: Chinese(\(s1), now \(afterChinese)) then ABC(\(s2), now \(previous))")
    if runOnce { exit(0) }
}

// Poll the current input source; this catches key-triggered and automatic changes alike.
while true {
    check()
    wait(0.03)
}
