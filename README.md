# doubao-input-auto-revert

实现从豆包输入法切出后，下次 Caps Lock 从 ABC 切出时不再恢复到豆包输入法的解决方案。

## 问题

macOS 的「用 Caps Lock 键切换到 ABC 输入法」是在 ABC 和**上一个用过的中文输入法**之间来回切换。只要用过一次豆包输入法，从 ABC 按 Caps Lock 回到的就是豆包，而不是系统自带的简体拼音。

## 方案

一个常驻的后台监听器 `ime-watch`：只要输入法从**豆包变成 ABC**，不论这次切换是按键触发的还是自动发生的，它都立刻做两步：

1. 先切到系统简体拼音（Pinyin – Simplified）；
2. 约 50 毫秒后切回 ABC。

这样「上一个用过的中文输入法」就变成了简体拼音，下次从 ABC 按 Caps Lock 回到的是简体拼音。

其他任何切换都不干预，包括「简体拼音 → ABC」和「豆包 → 简体拼音」。

它不依赖 Karabiner-Elements，也不需要管理员密码、辅助功能权限或输入监控权限。

## 前提条件

- macOS，已启用 **ABC** 和 **简体拼音** 两个输入法。
- 已安装 Xcode Command Line Tools（`xcode-select --install`），安装脚本用 `swiftc` 编译。

## 安装

```bash
./install.sh
```

脚本会编译 `src/ime-watch.swift`，把程序装到 `~/.local/share/doubao-input-auto-revert/`，注册为登录自启、退出后自动重启的后台服务，然后启动它。重复执行就是升级：重新编译并重启服务。

装好后 macOS 可能在「系统设置 → 通用 → 登录项与扩展」里提示新增了一个后台项目 `ime-watch`，这是正常的。

## 验证

不按任何键，直接用命令改变输入法：

```bash
im-select com.bytedance.inputmethod.doubaoime.pinyin   # 切到豆包
im-select com.apple.keylayout.ABC                      # 切到 ABC
im-select                                              # 应显示 ABC
```

然后看日志，应该有一次 `handled Doubao -> ABC` 的记录：

```bash
tail -5 ~/.local/share/doubao-input-auto-revert/ime-watch.log
```

```text
[2026-12-10 06:47:15.486] change: com.bytedance.inputmethod.doubaoime.pinyin -> com.apple.keylayout.ABC
[2026-12-10 06:47:15.581] handled Doubao -> ABC: Chinese(0, now com.apple.inputmethod.SCIM.ITABC) then ABC(0, now com.apple.keylayout.ABC)
```

`im-select` 不是本方案的一部分，只是用来测试。没有装的话，用鼠标在菜单栏的输入法菜单里切换也可以。

确认服务在运行：

```bash
launchctl print "gui/$(id -u)/com.hnrobert.ime-doubao-watch" | grep -E "pid =|state = running"
```

## 卸载

```bash
./install.sh --uninstall
```

会停止并注销后台服务，删除服务配置文件和安装目录。

## 文件

| 路径 | 作用 |
| --- | --- |
| `src/ime-watch.swift` | 监听器源码，只有一个文件，只依赖系统自带的 Carbon 和 Foundation |
| `launchd/com.hnrobert.ime-doubao-watch.plist` | 后台服务的配置模板，安装时把 `@@INSTALL_DIR@@` 替换成实际路径 |
| `install.sh` | 编译、安装、启动；带 `--uninstall` 时卸载 |

## 工作原理

输入法在系统里用字符串标识：

| 输入法 | 标识 |
| --- | --- |
| ABC | `com.apple.keylayout.ABC` |
| 简体拼音 | `com.apple.inputmethod.SCIM.ITABC` |
| 豆包输入法 | `com.bytedance.inputmethod.doubaoime.pinyin` |

监听器每 30 毫秒读一次当前输入法（`TISCopyCurrentKeyboardInputSource`），和上一次的比较：

- 上一次是豆包、这一次是 ABC，并且不是监听器自己在切换：触发处理。
- 其他变化：只记一条日志。

处理时用 `TISSelectInputSource` 先选中简体拼音，停顿 `--gap-ms` 指定的毫秒数（默认 50），再选中 ABC。监听器自己造成的两次变化不会再触发处理。

可选参数：`--gap-ms N` 调整两步之间的间隔，`--log PATH` 指定日志文件。服务启动时没有传参数，用的都是默认值。

### 读取当前输入法时的两个保险

系统在每个进程内部缓存「当前输入法」，只在文本输入服务的更新送达该进程的主消息循环时才刷新。监听器因此做了两件事，缺一个都出过问题：

- **等待时跑消息循环**，而不是单纯休眠。曾经有一版用纯休眠，循环还在跑，但读到的永远是启动时的那个值，日志里一条变化都没有。
- **每次读取前主动让系统刷新缓存**，并和系统偏好设置里的记录（`com.apple.HIToolbox` 的 `AppleSelectedInputSources`）交叉核对。两边不一致并持续约 0.3 秒时，以偏好设置的记录为准，并在日志里写一行 `input-source cache looks stuck`。

## 已知限制

- **两个输入法必须都已启用**。简体拼音或 ABC 没有启用时，监听器会在日志里写明原因然后退出。
- **只认「豆包 → ABC」这一种变化**。从豆包直接切到别的输入法不会触发。
- **有约 60 到 190 毫秒的延迟**。切换完成的瞬间菜单栏图标可能闪一下简体拼音。
- **没有在真实按键下验证过最终效果**。监听器的触发和两步切换用命令模拟验证过；「从 ABC 按 Caps Lock 回到简体拼音」依赖 Caps Lock 的系统行为，这部分没有自动化测试。

## 排错

- 日志里出现 `is not an enabled input source; exiting`：去「系统设置 → 键盘 → 输入法」里把简体拼音或 ABC 加回来。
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
