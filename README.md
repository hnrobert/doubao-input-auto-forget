# doubao-input-auto-revert

实现从豆包输入法切出后，下次按 Caps Lock / 中英键从 ABC 切出时不再恢复到豆包输入法，而是回到你指定的目标输入法（默认为系统自带的简体拼音）的解决方案。

## 问题

macOS 的「用 Caps Lock 键切换到 ABC 输入法」是在 ABC 和**上一个用过的中文输入法**之间来回切换。只要用过一次豆包输入法，从 ABC 再按 Caps Lock / 中英键回到的就是豆包，而不是你平时主力使用的中文输入法（如系统简体拼音、微信输入法、鼠须管等）。

## 方案

一个常驻的后台监听器 `ime-watch`：只要输入法从**豆包变成 ABC**，不论这次切换是按键触发的还是自动发生的，它都立刻做两步：

1. 先切到你在安装时选定的目标输入法（默认为系统自带的简体拼音 `Pinyin – Simplified`）；
2. 约 50 毫秒后切回 ABC。

这样「上一个用过的输入法」就变成了目标输入法，下次从 ABC 按 Caps Lock / 中英键回到的就是它，而不是豆包。

其他任何切换都不干预，包括「目标输入法 → ABC」和「豆包 → 目标输入法」。

它不依赖 Karabiner-Elements，也不需要管理员密码、辅助功能权限或输入监控权限。

## 前提条件

- macOS，已启用 **ABC**、**豆包输入法**，以及至少一个你希望切回的**目标输入法**（默认推荐系统自带的**简体拼音**，也可以是双拼、五笔、微信输入法、鼠须管 Rime、搜狗输入法等）。
- 已安装 Xcode Command Line Tools（`xcode-select --install`），安装脚本用 `swiftc` 编译。

## 系统推荐设置

为了让「用 Caps Lock / 中英键在英文和主力输入法间切换，仅在需要时临时切到豆包」的体验顺畅，建议按下面检查 macOS 系统设置（括号内为英文系统界面路径）：

### 1. 添加并启用输入法

打开 **系统设置 → 键盘 → 文字输入 → 输入法 → 编辑**（`System Settings → Keyboard → Text Input → Input Sources → Edit`）：

- 确认列表中已启用 **ABC**、**豆包输入法** 以及你的**目标输入法**（如「简体拼音」或第三方中文输入法）。
- 建议打开 **「在菜单栏中显示输入法菜单」**（`Show Input menu in menu bar`），方便随时确认当前输入法或手动切到豆包。

### 2. 开启 Caps Lock / 中英键中英切换

在同一页面（`输入法 → 编辑`）：

- 打开 **「使用大写锁定键切换“ABC”输入法」**（`Use the Caps Lock key to switch to and from ABC`）。
   - 国行等 Mac 键盘上该键帽印为 **中/英**，美版等键盘上印为 **Caps Lock（⇪）**，对应的是同一个开关。
   - 开启后，**短按**即可在 `ABC` 与你的目标输入法之间切换，**长按**可锁定全大写。
- 打开 **系统设置 → 键盘 → 键盘快捷键 → 修饰键**（`Keyboard Shortcuts → Modifier Keys`），确认 **大写锁定（⇪）键** 保持为默认的「大写锁定」，没有被改映射为 Control、Escape 或无操作。

### 3. 配置切入豆包输入法的方式（推荐）

日常用 Caps Lock / 中英键在 `ABC` 和目标输入法之间切换；需要临时使用豆包输入法（例如语音输入）时，建议配置以下任一快捷方式切入：

- **使用 🌐（地球 / Fn）键**：在 **系统设置 → 键盘** 中，把「按下 🌐 键时」（`Press 🌐 key to`）设为 **「更改输入法」**（`Change Input Source`），按一下即可在输入法之间轮换。
- **使用系统输入法快捷键**：在 **系统设置 → 键盘 → 键盘快捷键 → 输入法**（`Keyboard Shortcuts → Input Sources`）中，macOS 默认提供 **「选择上一个输入法」**（`⌃Space`）和 **「选择输入法菜单中的下一个输入法」**（`⌃⌥Space`）。如果和 Spotlight 等其他快捷键冲突（列表里会显示警告图标），给其中一项换键即可。

用完豆包后，直接按 **Caps Lock / 中英键** 切回 `ABC`，监听器便会自动把系统记忆重置为你的目标输入法。

### 4. 其他建议检查的设置

- **「自动切换到文稿的输入法」**（`Automatically switch to a document's input source`，位于 `输入法 → 编辑`）：
   - 不用特意改。调研时排查过这项设置，确认它不是问题的诱因，也不影响监听器（见文末「调研记录」）。
- **豆包内置的中英切换（如 `Shift`）**：
   - 豆包内部的英文模式不切换系统输入法，当前系统输入法仍然是豆包，不会触发监听器。要退出豆包并让系统忘掉它，按 **Caps Lock / 中英键** 切到系统 `ABC` 即可。
- **后台登录项**：
   - 安装后 macOS 会在 **系统设置 → 通用 → 登录项与扩展**（`General → Login Items & Extensions`）中列出后台项目 `ime-watch`，保持其为开启状态即可。

## 安装与配置

### 交互式安装向导（推荐）

```bash
./install.sh
```

脚本会编译 `src/ime-watch.swift`，扫描当前系统已启用的输入法，并弹出终端交互界面（TUI）供你选择目标输入法：

- 用 `↑`/`↓`（或 `j`/`k`、`Tab`）移动光标，`Enter` 确认；有多个输入法时也可直接按 `1`–`9` 快选。
- 默认预选系统简体拼音（若已安装过则预选当前配置，并标记为 `当前`）。
- 如果想要的目标输入法还没出现在列表里，可先到「系统设置 → 键盘 → 输入法」添加，再回到终端按 `r` 刷新列表。
- 按 `q`、`Esc` 或 `Ctrl-C` 可随时取消安装，不会改动已有文件或正在运行的服务。
- 选择框的文字跟随系统语言：系统语言里有中文就显示中文，否则显示英文；也可以用 `LC_ALL=zh_CN.UTF-8 ./install.sh`（或 `en_US.UTF-8`）强制指定。

以一台启用了简体拼音、微信输入法和鼠须管的机器为例，选择框长这样（光标所在项的详情显示在下方）：

```text
╭─ 选择目标输入法 ────────────────────────────────────────────── 3 个可选 ─╮
│                                                                          │
│  从豆包输入法切到 ABC 时，监听器会先切到这里选中的输入法，再立刻切回     │
│  ABC。这样下次按 Caps Lock / 中英键，回到的就是它，而不是豆包。          │
│                                                                          │
│    1. Pinyin – Simplified                                          默认  │
│  ❯ 2. 微信输入法                                                   当前  │
│    3. 鼠须管 (Rime)                                                      │
│                                                                          │
│  列表里没有想要的？到「系统设置 → 键盘 → 输入法」添加后按 r 刷新。       │
├──────────────────────────────────────────────────────────────────────────┤
│  名称  微信输入法  简体中文 · 输入法                                     │
│  标识  com.tencent.inputmethod.wetype.pinyin                             │
│  切换  ABC ⇄ 微信输入法  （Caps Lock / 中英键）                          │
├──────────────────────────────────────────────────────────────────────────┤
│  ↑/↓ 移动   Enter 确认   1-3 选择   r 刷新   q 取消                      │
╰──────────────────────────────────────────────────────────────────────────╯
```

确认后，脚本会把程序安装到 `~/.local/share/doubao-input-auto-revert/`，注册为登录自启、退出后自动重启的后台服务，然后启动它。重复执行 `./install.sh` 可用于**升级**或**更换目标输入法**。

### 命令行指定目标输入法

如果不想进入交互界面（例如脚本化部署），可以先列出当前系统已启用的输入法及其 ID：

```bash
./install.sh --list
```

再用 `--target` 直接指定目标输入法 ID 进行安装：

```bash
./install.sh --target com.apple.inputmethod.SCIM.ITABC
```

在无交互终端的环境（如管道或 CI）中直接运行 `./install.sh` 时，会自动沿用现有配置的目标输入法（首次安装则使用简体拼音）。

## 验证

不按任何键，直接用命令改变输入法：

```bash
im-select com.bytedance.inputmethod.doubaoime.pinyin   # 切到豆包
im-select com.apple.keylayout.ABC                      # 切到 ABC
im-select                                              # 应显示 ABC
```

然后看日志，应该有一次 `handled Doubao -> ABC` 的记录（其中 `target(...)` 为你选定的目标输入法）：

```bash
tail -5 ~/.local/share/doubao-input-auto-revert/ime-watch.log
```

```text
[2026-12-10 06:47:15.486] change: com.bytedance.inputmethod.doubaoime.pinyin -> com.apple.keylayout.ABC
[2026-12-10 06:47:15.581] handled Doubao -> ABC: target(0, now com.apple.inputmethod.SCIM.ITABC) then ABC(0, now com.apple.keylayout.ABC)
```

`im-select` 不是本方案的一部分，只是用来测试。没有装的话，用鼠标在菜单栏的输入法菜单里切换也可以。

确认服务在运行：

```bash
launchctl print "gui/$(id -u)/com.hnrobert.ime-doubao-watch" | grep -E "pid =|state = running"
```

## 卸载

```bash
./uninstall.sh
```

会停止并注销后台服务，删除 `~/Library/LaunchAgents/com.hnrobert.ime-doubao-watch.plist` 和 `~/.local/share/doubao-input-auto-revert/`。

## 文件

| 路径 | 作用 |
| --- | --- |
| `src/ime-watch.swift` | 监听器与交互式目标输入法选择器源码，单文件，只依赖系统自带的 Carbon 和 Foundation |
| `launchd/com.hnrobert.ime-doubao-watch.plist` | 后台服务的配置模板，安装时替换 `@@INSTALL_DIR@@` 和 `@@TARGET_ID@@` |
| `install.sh` | 编译、选择目标输入法、安装并启动后台服务（支持 `--target ID` 和 `--list`） |
| `uninstall.sh` | 停止并注销后台服务，删除服务配置和安装目录 |

## 工作原理

输入法在系统里用字符串标识（可用 `./install.sh --list` 查看本机所有已启用的输入法标识）：

| 输入法 | 标识 |
| --- | --- |
| ABC | `com.apple.keylayout.ABC` |
| 简体拼音（默认目标） | `com.apple.inputmethod.SCIM.ITABC` |
| 豆包输入法 | `com.bytedance.inputmethod.doubaoime.pinyin` |

监听器每 30 毫秒读一次当前输入法（`TISCopyCurrentKeyboardInputSource`），和上一次的比较：

- 上一次是豆包、这一次是 ABC，并且不是监听器自己在切换：触发处理。
- 其他变化：只记一条日志。

处理时用 `TISSelectInputSource` 先选中 `--target` 指定的目标输入法，停顿 `--gap-ms` 指定的毫秒数（默认 50），再选中 ABC。监听器自己造成的两次变化不会再触发处理。

`ime-watch` 支持的参数：

- `--target ID`：指定回切的目标输入法 ID（默认 `com.apple.inputmethod.SCIM.ITABC`，安装时会写入 launchd 配置）
- `--gap-ms N`：调整两步之间的间隔毫秒数（默认 50）
- `--log PATH`：指定日志文件
- `--once`：处理完第一次 `豆包 → ABC` 后退出（用于测试）
- `--list` / `--pick` / `--check ID`：供 `install.sh` 列出、交互选择和校验目标输入法

### 读取当前输入法时的两个保险

系统在每个进程内部缓存「当前输入法」，只在文本输入服务的更新送达该进程的主消息循环时才刷新。监听器因此做了两件事，缺一个都出过问题：

- **等待时跑消息循环**，而不是单纯休眠。曾经有一版用纯休眠，循环还在跑，但读到的永远是启动时的那个值，日志里一条变化都没有。
- **每次读取前主动让系统刷新缓存**，并和系统偏好设置里的记录（`com.apple.HIToolbox` 的 `AppleSelectedInputSources`）交叉核对。两边不一致并持续约 0.3 秒时，以偏好设置的记录为准，并在日志里写一行 `input-source cache looks stuck`。

## 已知限制

- **ABC 和所选目标输入法必须都已启用**。任一个被移除或未启用时，监听器会在日志里写明原因然后退出；若更换了常用输入法，重新运行 `./install.sh` 重新选择即可。
- **只认「豆包 → ABC」这一种变化**。从豆包直接切到别的输入法不会触发。
- **有约 60 到 190 毫秒的延迟**。切换完成的瞬间菜单栏图标可能闪一下目标输入法。
- **没有在真实按键下验证过最终效果**。监听器的触发和两步切换用命令模拟验证过；「从 ABC 按 Caps Lock 回到目标输入法」依赖 Caps Lock 的系统行为，这部分没有自动化测试。

## 排错

- 日志里出现 `is not an enabled input source; exiting`：去「系统设置 → 键盘 → 输入法」把 ABC 或你设定的目标输入法加回来，或者重新运行 `./install.sh` 改选当前启用的其他输入法。
- 日志里只有 `change:` 没有 `handled`：说明输入法不是直接从豆包变到 ABC 的。
- 服务不在运行：重新执行 `./install.sh`；错误输出在安装目录的 `ime-watch.err`。

## 调研记录

最终方案之前走过一条用 Karabiner-Elements 改键的弯路，下面是当时验证过的事实，留作参考。

### 试过并放弃的做法

用 Karabiner-Elements 17.0.0 把 Caps Lock 改成「ABC 和简体拼音之间切换」。问题是切换之后，终端里的文本框经常不把按键交给输入法：菜单栏显示简体拼音，打出来的却是英文字母，直到切换一次窗口才恢复。

### 验证过的事实

- **诱因是系统快捷键**。规则里切到 ABC 用的是系统的「选择上一个输入法」快捷键（⌃⌥Space）。只要经过它切到 ABC，这个文本框之后怎么切回中文都接不上输入法；不用它，来回切换 7 轮都正常。复现 3 次，全部一致。
- **Karabiner 17 不接受规则里的 `select_input_source` 动作**。按语言、按输入模式、按输入法三种写法的规则都不会触发，而匹配条件完全相同、只把动作换成别的的规则可以触发。
- **Karabiner 启动的程序没有权限发模拟按键**。用 `AXIsProcessTrusted()` 检查返回否，退格和回车都发不出去。
- **im-select 和自己写的切换程序用的是同一个接口**，都是 `TISSelectInputSource`，换它没有区别。
- **豆包切中英文不切换系统输入法**。它的英文模式是内部状态，所以不存在输入框绑定错位的问题。它切换系统输入法时用的也是公开的 `TISSelectInputSource`。

### 排除掉的错误猜测

以下几项当时都怀疑过，后来被数据否定：大写锁定状态、豆包主动抢回输入法、系统的「自动切换到文稿的输入法」设置、输入法变化的系统通知。

「自动切换到文稿的输入法」的设置在排查中被临时关过，之后已经恢复为开启。

### 最终选择

放弃改键，Karabiner-Elements 已经卸载。Caps Lock 恢复为系统原本的行为，只保留这个独立的监听器。
