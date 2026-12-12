# ObservationTimeUnlocker — 移除 Chicken 模式下的猎人等待

适用于 **MECCHA CHAMELEON**（Unreal Engine 5.6，[UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) 4.0.0）的模组。

本模组默认将 Chicken 模式的猎人等待时间设为 `0`，由允许模组的私有大厅房主运行。
大厅符合条件时，修改后的等待时间会跨回合保留。游戏钩子检测到条件变化后，模组可以恢复原值。

```
原版：      [ 加载 ] -> [ 猎人等待 ] -> 狩猎
安装模组：  [ 加载 ] ------------------> 狩猎
```

适合和朋友进行私有对局。模组只修改猎人的等待时间。

[![Release](https://img.shields.io/github/v/release/Nirok85/ObservationTimeUnlocker)](https://github.com/Nirok85/ObservationTimeUnlocker/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

**语言：** [Русский](README.md) · [English](README.en.md) · **中文**

---

## 目录

- [快速开始](#快速开始)
- [模组具体做什么](#模组具体做什么)
- [系统要求](#系统要求)
- [安装](#安装)
- [验证模组是否生效](#验证模组是否生效)
- [配置](#配置)
- [工作原理](#工作原理)
- [仅限私有大厅](#仅限私有大厅)
- [已知限制](#已知限制)
- [兼容性](#兼容性)
- [卸载](#卸载)
- [验证状态](#验证状态)
- [构建与测试](#构建与测试)
- [仓库结构](#仓库结构)
- [多语言文档](#多语言文档)
- [许可证与致谢](#许可证与致谢)

---

## 快速开始

1. 如果还没装，先把 **UE4SS 4.0.0** 装进游戏（见[系统要求](#系统要求)）。
2. 从[发布页面](https://github.com/Nirok85/ObservationTimeUnlocker/releases)下载
   `ObservationTimeUnlocker-v1.0.1.zip`。
3. 把压缩包里的 `ObservationTimeUnlocker` 文件夹解压到
   `<游戏目录>\Chameleon\Binaries\Win64\ue4ss\Mods\`。
4. 在同一目录的 `mods.txt` 中加入一行：

   ```text
   ObservationTimeUnlocker : 1
   ```

5. 启动游戏并查看 `ue4ss\UE4SS.log`（见[验证](#验证模组是否生效)）。

安装脚本不在发布包中：它只保留在仓库副本里，只有需要处理源码时才用得上。
启用/禁用、多份游戏副本等细节见 [docs/INSTALL.zh-CN.md](docs/INSTALL.zh-CN.md)。

---

## 模组具体做什么

| 情况 | 模组行为 |
| --- | --- |
| 你是允许模组的私有 Chicken 大厅房主 | `ChickenHunterWait` 默认设为 `0` |
| 公开会话、启用跨平台联机或带有“禁止模组”标记 | 默认跳过写入 |
| 当前不是 Chicken 模式 | 不修改 |
| 你是客户端而不是房主 | 不修改 |
| 离开 Chicken、GameState 丢失、会话不再符合条件 | 在第一个发现此情况的钩子上，如果字段中仍是模组写入的数字，则写回原值 |
| 符合条件的大厅中回合结束 | 保留修改后的等待时间 |
| 符合条件的大厅中切换地图 | 旧世界的记录直接被丢弃（不对旧世界写入）；新世界在模组再次应用计时器时获得自己的记录 |
| 字段被外部修改（大厅界面、地图设置） | 大厅符合条件时模组重新写入 `target_wait`；恢复时不会覆盖更新的第三方值 |
| 地图加载时 Blueprint 钩子尚未就绪 | 通过 `RegisterInitGameStatePostHook` 提前介入，并重复尝试安装钩子 |
| 修改了 `config.lua` | 只在脚本加载时读取一次：改动在重启游戏或重载模组后生效 |

以上行为都可以在
[`Scripts/config.lua`](Mod/ObservationTimeUnlocker/Scripts/config.lua) 中调整，无需改代码：
参见[配置](#配置)与 [docs/CONFIG.zh-CN.md](docs/CONFIG.zh-CN.md)。

---

## 系统要求

| 组件 | 版本 | 说明 |
| --- | --- | --- |
| 游戏 | MECCHA CHAMELEON 4.4.0，Steam 构建 `26941972` | AppID `4704690`，Unreal Engine 5.6 |
| 加载器 | **UE4SS 4.0.0**，提交 `30afe5ff` | 仅在该版本上验证 |
| 模组 | 本仓库，v1.0.1 | 纯 Lua，不含 `.dll` |

Lua 模组由 UE4SS 加载。测试使用了上表所列的加载器版本。

本仓库不包含 UE4SS 本身。你需要
`<游戏目录>\Chameleon\Binaries\Win64\ue4ss\` 下的 `UE4SS.dll`，以及放在
`PenguinHotel-Win64-Shipping.exe` 旁边的代理 DLL（`dwmapi.dll`、`winmm.dll` 或
`xinput1_3.dll`）。

---

## 安装

完整的步骤、启用与禁用、多份游戏副本和故障排查见
[docs/INSTALL.zh-CN.md](docs/INSTALL.zh-CN.md)。简要说明：

**从发布包手动安装。** 把 `ObservationTimeUnlocker` 文件夹复制到 `ue4ss\Mods\`，
并在 `ue4ss\Mods\mods.txt` 中加入 `ObservationTimeUnlocker : 1`。建议放在
`; Built-in keybinds, do not move up!` 这行注释之前。对手动安装来说这是唯一的启用
方式：压缩包中既没有 `enabled.txt`，也没有 `Scripts/config.lua`。
从 v1.0.0 手动升级时，请删除旧的 `enabled.txt`，并保留已有的 `Scripts/config.lua`。

**Thunderstore（模组管理器）。** 模组已发布到
[MECCHA CHAMELEON 社区](https://thunderstore.io/c/meccha-chameleon/)：
[`goodteam/ObservationTimeUnlocker`](https://thunderstore.io/c/meccha-chameleon/p/goodteam/ObservationTimeUnlocker/)。
通过 Thunderstore Mod Manager / r2modman 安装，加载器 `MecchaChameleon_UE4SS`
作为依赖自动安装，启用和禁用由管理器控制，这种安装方式不需要手动修改 `mods.txt`。
构建与发布见 [docs/THUNDERSTORE.md](docs/THUNDERSTORE.md)。

**从仓库副本安装。** 发布包中不含安装脚本。如果你有仓库副本（脚本旁边是
`Mod\ObservationTimeUnlocker`），可以运行 `.\Install-ObservationTimeUnlocker.ps1`；
装了多份游戏时加上 `-GameDir '<路径>'`，卸载用 `-Uninstall`。

从发布包安装后的目录结构：

```text
<游戏目录>\Chameleon\Binaries\Win64\ue4ss\Mods\
└── ObservationTimeUnlocker\
    └── Scripts\
        ├── config_defaults.lua
        ├── config.lua              # 不存在时首次启动自动创建
        ├── main.lua
        └── otu_session.lua
```

---

## 验证模组是否生效

打开 `<游戏目录>\Chameleon\Binaries\Win64\ue4ss\UE4SS.log`，查找带
`[ObservationTimeUnlocker]` 前缀的行：

```text
[ObservationTimeUnlocker] v1.0.1 loaded (target=0, session=private-only); hooks install when the world is available
[ObservationTimeUnlocker] Chicken hunter wait 45 -> 0 (private session with mods permitted)
[ObservationTimeUnlocker] Chicken hunter wait restored to 45 (not Chicken mode)
```

第一行在脚本加载时出现，**早于**钩子安装，本身并不说明计时器是否被应用。第二行表示
引擎接受了新值（`45` 是游戏原本的值，你那里会是别的数字）。第三行表示模组在离开
目标状态后写回了原值。

如果只有启动日志，计时器可能已经是设定值。还可以检查以下情况：

- 模组没有在 `mods.txt` 中启用，或者放错了目录；
- 你不是房主、不在 Chicken 模式，或者会话是公开的/禁止模组的 —— 这是预期行为，不是故障；
- 日志中有 `hook unavailable ...` —— 游戏没有找到对应的 Blueprint 函数（通常是更新
  之后）；`Update failed: ...` —— 属性写入或读取失败；
- 在 `config.lua` 中设置 `debug_log = true`，模组就会写出**为什么**跳过了这一回合
  （`not applying: not Chicken mode`、`not applying: session is not private` 等），
  以及恢复时发生了什么。

---

## 配置

只修改 `Scripts/config.lua`，它在更新时**不会被覆盖**。新发布包中不含该文件，模组会在
首次启动时自动创建。默认值在 `config_defaults.lua` 中，该文件会在更新时被替换，所以
个人设置请写进 `config.lua`。文件只在脚本加载时读取一次：改动（包括
`enabled = false`）在重启游戏或重载模组后生效，而不是即时生效。

```lua
-- Mod/ObservationTimeUnlocker/Scripts/config.lua
return {
    -- 等待更短，而不是完全取消
    target_wait = 3,
    -- 在 UE4SS.log 中输出诊断信息
    debug_log = true,
}
```

| 键 | 默认值 | 说明 |
| --- | --- | --- |
| `enabled` | `true` | 总开关。`false` 时不写入计时器、也不恢复；在下次脚本加载时生效 |
| `target_wait` | `0` | 写入 `ChickenHunterWait` 的值（秒），范围 `0`–`3600`。`0` 取消等待，`3` 缩短等待，高于原值的数字会延长等待 |
| `require_private_session` | `true` | 要求私有且允许模组的会话。`false` 时取消该检查 |
| `allow_unverified_session` | `false` | 允许在完全无法检查会话（没有在线会话或子系统）且网络模式确认为 `NM_Standalone` 的离线游戏中使用。listen 主机、专用服务器、客户端和未知模式都会被跳过：无法把 LAN 主机与在线大厅区分开；不会开放公开大厅或禁止模组的大厅 |
| `restore_on_exit` | `true` | 会话不再符合条件时写回原值。`false` 时丢弃记录并保留缩短后的值，直到游戏本身（新世界/GameMode 默认值）或其他写入者修改它 |
| `debug_log` | `false` | 输出详细的策略判断日志 |

完整说明、示例与校验规则见 [docs/CONFIG.zh-CN.md](docs/CONFIG.zh-CN.md)。数值会被校验：
`target_wait` 必须是 `0` 到 `3600`（含）之间的有限数字；负数、`NaN`、无穷大和大于
`3600` 的值会回退到 `0` 并在日志中提示。游戏 4.4.0 以整秒存储等待时间，
因此模组会将小数向下取整。

---

## 工作原理

简要说明：

1. 模组挂接 `BP_GameMode_cLeon_C` 的 `GameTimerClear` —— 游戏在 Chicken 开局逻辑把
   `ChickenHunterWait` 复制到 `CurrentTimer` **之前**调用它。
2. 检查房主权限、类名、Chicken 模式（`GameMode == 3`）及会话策略。
   默认策略检查会话是否私有、是否启用跨平台联机以及有无 `SearchTag_37`。
3. 整数计时器使用整秒。写入后，模组记录从引擎读回的精确值。
4. 记录原值和 GameMode 对象地址。在第一个发现条件不再成立的钩子上写回原值 —— 但仅当
   字段中仍是模组写入的值，并且读回验证成功。

模组对计时器的所有权不会随回合结束而结束：只要大厅符合条件，它会在每个符合条件的钩子
上重新写入，因此修改后的等待时间会跨回合保留。原值在模式或会话
不再符合条件时写回。切换地图不算恢复：旧世界的记录被丢弃，新世界中模组会重新应用计时器。
如果恢复失败，回滚记录会保留，并在下一个符合条件的钩子上重试。

所有 Blueprint 事实（属性名、`GameTimerClear` 的调用顺序、`IsPrivate`/`SessionTag`
的结构、`SearchTag_37` 的含义）和完整钩子列表见
[docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md)（俄语，维护者文档）。

---

## 仅限私有大厅

默认策略只允许私有且允许模组的会话。`IsPrivate = false`、`CrossPlay = true`
与 `SearchTag_37` 均会阻止写入；无法验证会话时也会跳过。
`require_private_session = false` 可显式停用会话策略。判断原因会写入 `debug_log`
（`not applying: ...`、`unverified standalone session accepted: ...`）。

原因很简单：计时器是服务端状态，在公开大厅修改它会改变其他人的游戏体验。如果你需要
在无法检查会话的离线游戏中生效，可以显式打开
`allow_unverified_session = true` —— 请只在你能控制参与者的对局中这样做。该选项只
接受**完全**无法检查的会话，并且只在网络模式确认为 `NM_Standalone`（`NetMode = 0`）
时生效。它不会开放 listen 主机（`NetMode = 2`）：那只能说明这台机器是房主，LAN 游戏
和在线大厅都可能是这样，而 Unreal 在该状态下没有可靠的 LAN 标志。客户端、专用服务器
和读不到的模式同样会被跳过；如果会话中读到了拒绝信息，它不会生效，也不会打开公开大厅。

---

## 已知限制

- 默认跳过公开大厅、跨平台联机以及禁止模组的会话。
- 客户端不生效：计时器由服务端决定。
- 不会缩短已经开始倒计时的回合：模组在狩猎开始前写入。
- 回合结束时不恢复：符合条件的大厅中缩短后的计时器跨回合保留，原值在大厅不再符合条件时写回。
- `config.lua` 的修改和 `enabled = false` 在下次脚本加载时生效；被禁用的脚本不会写回已经缩短的计时器。
- 游戏更新可能更改 Blueprint 钩子或属性。日志可用于区分缺失钩子、缺失属性和写入失败。
- `NM_Standalone` 离线游戏需要 `allow_unverified_session = true`；该选项不会开放
  LAN listen 主机（无法与在线大厅区分），也不会开放公开大厅。
- 在非 ANSI 的 Windows 路径下（用户名、Steam 库或游戏目录含西里尔字母或 CJK），模组
  可以工作，但 `Scripts/config.lua` 可能不会自动创建 —— 此时模组使用内置默认值，
  也可以手动创建该文件。

完整列表见 [docs/LIMITATIONS.zh-CN.md](docs/LIMITATIONS.zh-CN.md)。

---

## 兼容性

- **SizeScoreMod** 和 **WhistleMinimap** 均为可选。本模组自带 Lua 辅助模块，
  实机测试时单独运行。
- **同样写入 `ChickenHunterWait` 的模组** —— 可能冲突：最后写入者覆盖先前的值，而本
  模组会在每个符合条件的钩子上重新写入自己的值。不要同时运行两个管理同一计时器的模组。
- 房主修改服务端计时器。实机大厅测试未覆盖客户端行为。

---

## 卸载

手动卸载：删除 `Mods\ObservationTimeUnlocker` 文件夹，并删掉 `mods.txt` 中的
`ObservationTimeUnlocker : N` 行。不要删除 UE4SS 的文件和其他模组 —— 其他模组也依赖
它们。如果文件夹来自模组管理器，里面可能有 `enabled.txt`：此时 `mods.txt` 中的
`: 0` 无法禁用模组 —— 请删除文件夹，或至少删除该文件。

从仓库副本安装的话：

```powershell
.\Install-ObservationTimeUnlocker.ps1 -Uninstall
```

安装脚本会删除文件夹，并在 `mods.txt` 中留下 `ObservationTimeUnlocker : 0`，同时把你的
`config.lua` 保存为 `ObservationTimeUnlocker.config.lua.bak`。

---

## 验证状态

- **实机测试。** Steam 构建 `26941972` 的两个私有 Chicken 大厅已测试。
  允许模组时，`target_wait = 2.9` 将等待时间从 10 秒改为 2 秒；启用跨平台联机时跳过写入。
- **自动化测试。** 覆盖 Lua 5.4 行为、临时目录中的安装脚本、两种压缩包格式和发布器离线自检。
  参见 [docs/TESTING.md](docs/TESTING.md)（俄语）。
- **验证范围。** 完整回合、单人游戏和通过模组管理器安装仍需实机验证。

---

## 构建与测试

完整测试在 Windows 和 Python 3.12 上运行。

```powershell
python -m pip install -r tools/requirements.txt   # lupa，用于运行 Lua 测试
python tests\run_tests.py                          # 完整本地测试
python tests\run_tests.py --only spec              # 只跑行为测试
python tools\build_release.py                      # 生成 dist\ObservationTimeUnlocker-v1.0.1.zip
python tools\build_release.py --check              # 校验压缩包与源码一致
```

压缩包是可复现构建：固定时间戳、排序、规范化权限，因此同一个提交总是产出完全相同的字节。
同时生成 `SHA256SUMS.txt`。

---

## 仓库结构

```text
.
├── Mod/ObservationTimeUnlocker/   # 模组源码
│   ├── enabled.txt               # Thunderstore 包的标记文件（不进入发布 ZIP）
│   └── Scripts/
│       ├── main.lua               # 钩子、策略、写入计时器
│       ├── otu_session.lua        # 会话隐私、钩子安装
│       ├── config_defaults.lua    # 默认值（更新时被覆盖）
│       └── config.lua             # 你的设置模板（首次启动时创建）
├── legacy/v0.1-prototype/         # 最初的原型，仅作历史记录
├── docs/                          # 安装、配置、原理、测试、发布
├── tools/                         # 打包、lint、依赖
├── tests/                         # UE4SS 模拟、行为测试、运行器
├── dist/                          # 本地构建产物（不进 git）
└── Install-ObservationTimeUnlocker.ps1   # 仅用于仓库副本
```

---

## 多语言文档

| 文档 | Русский | English | 中文 |
| --- | --- | --- | --- |
| 介绍 | [README.md](README.md) | [README.en.md](README.en.md) | **README.zh-CN.md** |
| 安装 | [docs/INSTALL.md](docs/INSTALL.md) | [docs/INSTALL.en.md](docs/INSTALL.en.md) | [docs/INSTALL.zh-CN.md](docs/INSTALL.zh-CN.md) |
| 配置 | [docs/CONFIG.md](docs/CONFIG.md) | [docs/CONFIG.en.md](docs/CONFIG.en.md) | [docs/CONFIG.zh-CN.md](docs/CONFIG.zh-CN.md) |
| 限制 | [docs/LIMITATIONS.md](docs/LIMITATIONS.md) | [docs/LIMITATIONS.en.md](docs/LIMITATIONS.en.md) | [docs/LIMITATIONS.zh-CN.md](docs/LIMITATIONS.zh-CN.md) |

面向用户的文档提供三种语言。维护者文档（[HOW-IT-WORKS](docs/HOW-IT-WORKS.md)、
[TESTING](docs/TESTING.md)、[RELEASING](docs/RELEASING.md)）目前只有俄语版本；其中的
命令和日志片段是通用的，代码注释为英语。翻译这些文档时请保持同一结构，`tools/lint_lua.py`
会检查语言版本是否齐全、README 之间的语言切换链接是否有效。

---

## 许可证与致谢

代码使用 [MIT](LICENSE) 许可证。

- [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) —— 加载器，没有它就没有模组；这里只使用其公开的 Lua API。
- [SizeScoreMod](https://github.com/Nirok85/SizeScoreMod) —— 游戏 Blueprint 属性的分析与安装约定，
  本模组由此发展而来。
- MECCHA CHAMELEON 及其开发者与本项目无关；本仓库不分发任何游戏文件。

### AI 使用说明

本模组与本仓库的初版由 AI 代理（DeepSeek Harness，模型 `deepseek-flash`）与人类作者协作完成：
代码结构、文档（含本中文翻译）、测试、安装脚本和发布准备由代理产出，原始想法、游戏访问权限与
验收由人类负责。OpenAI Codex 为 v1.0.1 提供修复、实机大厅测试和文档更新。
Blueprint 事实来自为 `SizeScoreMod` 所做的分析。所有自动检查都可以用
[构建与测试](#构建与测试)中的命令复现。
