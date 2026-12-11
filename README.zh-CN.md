# ObservationTimeUnlocker — 移除 Chicken 模式下的猎人等待

适用于 **MECCHA CHAMELEON**（Unreal Engine 5.6，[UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) 4.0.0）的模组。

在 Chicken 模式中，游戏会把猎人按住一段时间才开始狩猎，这段等待时间存放在
`BP_GameMode_cLeon_C.ChickenHunterWait` 中。本模组会在**允许模组的私有会话的房主**
机器上把该属性写为 `0`，让回合立即开始；一旦模式或会话不再符合条件，就把原值写回去。

```
原版：      [ 加载 ] -> [ 猎人等待 ] -> 狩猎
安装模组：  [ 加载 ] ------------------> 狩猎
```

> **适用场景。** 与朋友的私有对局，或者只想省掉开局空等的练习局。模组**不会在
> 公平对局中带来优势**：它在公开大厅和禁止模组的会话中完全不生效，也不会改变得分、
> 不会让猎人更容易找到人。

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
   `ObservationTimeUnlocker-v1.0.0.zip`。
3. 把压缩包里的 `ObservationTimeUnlocker` 文件夹解压到
   `<游戏目录>\Chameleon\Binaries\Win64\ue4ss\Mods\`。
4. 在同一目录的 `mods.txt` 中加入一行：

   ```text
   ObservationTimeUnlocker : 1
   ```

5. 启动游戏并查看 `ue4ss\UE4SS.log`（见[验证](#验证模组是否生效)）。

不想手动做第 3、4 步的话，发布包里带有安装脚本：

```powershell
.\Install-ObservationTimeUnlocker.ps1
```

它会自动在 Steam 库中找到游戏、检查 UE4SS、复制文件并修改 `mods.txt`（修改前会备份）。

---

## 模组具体做什么

| 情况 | 模组行为 |
| --- | --- |
| Chicken 回合加载中，你是允许模组的私有会话房主 | `ChickenHunterWait` 变为 `0` |
| 公开会话，或带有“禁止模组”标记 | 不修改 |
| 当前不是 Chicken 模式 | 不修改 |
| 你是客户端而不是房主 | 不修改 |
| 离开 Chicken、切换地图、会话不再符合条件 | 如果字段里仍是模组写入的 `0`，则写回原值 |
| 字段被外部修改（大厅界面、地图设置） | 不覆盖：更新的值优先 |
| 地图加载时 Blueprint 钩子尚未就绪 | 通过 `RegisterInitGameStatePostHook` 提前介入，并重复尝试安装钩子 |

以上行为都可以在
[`Scripts/config.lua`](Mod/ObservationTimeUnlocker/Scripts/config.lua) 中调整，无需改代码：
参见[配置](#配置)与 [docs/CONFIG.zh-CN.md](docs/CONFIG.zh-CN.md)。

---

## 系统要求

| 组件 | 版本 | 说明 |
| --- | --- | --- |
| 游戏 | MECCHA CHAMELEON，Steam AppID `4704690` | Unreal Engine 5.6 |
| 加载器 | **UE4SS 4.0.0**，提交 `30afe5ff` | 仅在该版本上验证 |
| 模组 | 本仓库，v1.0.0 | 纯 Lua，不含 `.dll` |

没有 UE4SS 模组不会加载：它只是一个普通的 Lua 模组，不是独立程序。其他加载器版本
大概率也能用（模组只使用稳定的 Lua API），但验证过的是 4.0.0。

本仓库不包含 UE4SS 本身。你需要
`<游戏目录>\Chameleon\Binaries\Win64\ue4ss\` 下的 `UE4SS.dll`，以及放在
`PenguinHotel-Win64-Shipping.exe` 旁边的代理 DLL（`dwmapi.dll`、`winmm.dll` 或
`xinput1_3.dll`）。

---

## 安装

完整的步骤、手动安装、多份游戏副本和故障排查见
[docs/INSTALL.zh-CN.md](docs/INSTALL.zh-CN.md)。简要说明：

**安装脚本（推荐）。** 在解压后的发布包或仓库副本中运行：

```powershell
# 自动查找游戏
.\Install-ObservationTimeUnlocker.ps1

# 如果装了多份游戏
.\Install-ObservationTimeUnlocker.ps1 -GameDir 'D:\SteamLibrary\steamapps\common\MECCHA CHAMELEON'
```

**手动安装。** 把 `ObservationTimeUnlocker/` 复制到 `ue4ss\Mods\`，并在
`ue4ss\Mods\mods.txt` 中加入 `ObservationTimeUnlocker : 1`。建议放在
`; Built-in keybinds, do not move up!` 这行注释之前。

**Thunderstore（模组管理器）。** 模组已发布到
[MECCHA CHAMELEON 社区](https://thunderstore.io/c/meccha-chameleon/)：
[`goodteam/ObservationTimeUnlocker`](https://thunderstore.io/c/meccha-chameleon/p/goodteam/ObservationTimeUnlocker/)。
通过 Thunderstore Mod Manager / r2modman 安装，加载器 `MecchaChameleon_UE4SS`
作为依赖自动安装。构建与发布见 [docs/THUNDERSTORE.md](docs/THUNDERSTORE.md)。

安装后的目录结构：

```text
<游戏目录>\Chameleon\Binaries\Win64\ue4ss\Mods\
└── ObservationTimeUnlocker\
    ├── enabled.txt
    └── Scripts\
        ├── config.lua
        ├── config_defaults.lua
        ├── main.lua
        └── otu_session.lua
```

---

## 验证模组是否生效

打开 `<游戏目录>\Chameleon\Binaries\Win64\ue4ss\UE4SS.log`，查找带
`[ObservationTimeUnlocker]` 前缀的行：

```text
[ObservationTimeUnlocker] v1.0.0 loaded (target=0, session=private-only)
[ObservationTimeUnlocker] Chicken hunter wait 45 -> 0 (private session with mods permitted)
```

第一行在模组加载时出现，第二行表示计时器确实被清零了（`45` 是游戏原本的值，你那里
会是别的数字）。

如果完全没有这些行：

- 模组没有在 `mods.txt` 中启用，或者放错了目录；
- 你不是房主、不在 Chicken 模式，或者会话是公开的/禁止模组的 —— 这是预期行为，不是故障；
- 在 `config.lua` 中设置 `debug_log = true`，模组就会写出**为什么**跳过了这一回合
  （`not applying: not Chicken mode`、`session is not private` 等）。

---

## 配置

只修改 `Scripts/config.lua`，它在更新时**不会被覆盖**。默认值在
`config_defaults.lua` 中，该文件会在更新时被替换，所以个人设置请写进 `config.lua`。

```lua
-- Mod/ObservationTimeUnlocker/Scripts/config.lua
return {
    -- 缩短等待而不是完全取消
    target_wait = 3,
    -- 在 UE4SS.log 中输出诊断信息
    debug_log = true,
}
```

| 键 | 默认值 | 说明 |
| --- | --- | --- |
| `enabled` | `true` | 总开关。`false` 时写回原计时器并停止写入 |
| `target_wait` | `0` | 写入 `ChickenHunterWait` 的值（秒）。`0` 取消等待，`3` 只是缩短 |
| `require_private_session` | `true` | 要求私有且允许模组的会话。`false` 时取消该检查 |
| `allow_unverified_session` | `false` | 允许在无法检查会话时工作（单人、LAN）。仅用于可信对局 |
| `restore_on_exit` | `true` | 离开目标状态时写回原值 |
| `debug_log` | `false` | 输出详细的策略判断日志 |

完整说明、示例与校验规则见 [docs/CONFIG.zh-CN.md](docs/CONFIG.zh-CN.md)。数值会被校验：
负数、非数字和 `NaN` 的 `target_wait` 会回退到 `0` 并在日志中提示，而不是把无效值写进游戏计时器。

---

## 工作原理

简要说明：

1. 模组挂接 `BP_GameMode_cLeon_C` 的 `GameTimerClear` —— 游戏在 Chicken 开局逻辑把
   `ChickenHunterWait` 复制到 `CurrentTimer` **之前**调用它。
2. 此时检查：我们是否有 authority（房主）、类名是否正确、是否为 Chicken 模式
   （`GameMode == 3`）、会话是否私有且不带 `SearchTag_37`。
3. 写入 `0`，然后把属性读回来确认引擎接受了新值。
4. 记录原值和 GameMode 对象地址。离开目标状态时写回原值 —— 但仅当字段中仍是模组写入的值。

所有 Blueprint 事实（属性名、`GameTimerClear` 的调用顺序、`IsPrivate`/`SessionTag`
的结构、`SearchTag_37` 的含义）和完整钩子列表见
[docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md)（俄语，维护者文档）。

---

## 仅限私有大厅

模组有意**只在允许模组的私有会话的房主端**生效，其余情况保持沉默。这个检查是
“失败即关闭”的：无法验证绝不等于允许。如果会话子系统不可用或属性结构与预期不符，
模组什么都不做。

原因很简单：计时器是服务端状态，在公开大厅修改它会改变其他人的游戏体验。如果你需要
在单人游戏或 LAN 中生效（那里无法检查会话），可以显式打开
`allow_unverified_session = true` —— 请只在你能控制参与者的对局中这样做。

---

## 已知限制

- 公开大厅和带“禁止模组”标记的会话中不生效 —— 这是设计。
- 客户端不生效：计时器由服务端决定。
- 不会缩短已经开始倒计时的回合：模组在狩猎开始前写入。
- 游戏更新后 Blueprint 属性名可能变化，此时模组会停止生效（日志中会显示钩子未安装）。
- 单人与 LAN 需要 `allow_unverified_session = true`。

完整列表见 [docs/LIMITATIONS.zh-CN.md](docs/LIMITATIONS.zh-CN.md)。

---

## 兼容性

- **SizeScoreMod** —— 兼容。本模组原先作为 `Mods/ObservationTimeUnlocker` 随它发布；
  这里的 1.0.0 不再依赖它的 `shared/MecchaSession` 库，可以单独使用，也可以与之并存。
- **WhistleMinimap** 及其他 UE4SS 模组 —— 没有冲突：模组不修改别人的 `mods.txt`
  条目，也不覆盖全局名称。
- **原版客户端** —— 在私有大厅里它们的计时器同样会立即开始，因为值是服务端修改并按普通
  回合状态同步的。

同时安装本模组和 `SizeScoreMod` 不需要额外配置，两者互不依赖。

---

## 卸载

用安装脚本：

```powershell
.\Install-ObservationTimeUnlocker.ps1 -Uninstall
```

它会删除文件夹，并在 `mods.txt` 中留下 `ObservationTimeUnlocker : 0`，同时把你的
`config.lua` 保存为 `ObservationTimeUnlocker.config.lua.bak`。

手动卸载：删除 `Mods\ObservationTimeUnlocker` 文件夹，并删掉 `mods.txt` 中的
`ObservationTimeUnlocker : N` 行。不要删除 UE4SS 的文件和其他模组 —— 其他模组也依赖它们。

---

## 验证状态

如实说明验证范围：

- **自动化验证。** 84 项检查在 UE4SS 模拟环境中运行真实的 `main.lua`：会话隐私、
  `SearchTag_37`、模式、authority、写入与恢复、失败路径、属性异常、钩子重试、配置校验。
  参见 [docs/TESTING.md](docs/TESTING.md)（俄语）。
- **与游戏比对。** 类名、属性名、`GameTimerClear` 的调用顺序和 `SearchTag_37` 的语义
  来自开发 `SizeScoreMod` 时对游戏预制包的分析（Steam build `26941972`）。
- **安装脚本验证。** 安装与卸载在模拟游戏目录的临时树上完整跑过。
- **未验证。** 本仓库作者没有在真实对局中实际测试这一版本。五步手动检查清单见
  [docs/TESTING.md](docs/TESTING.md#ручная-проверка-в-игре)；如有异常，请把 `UE4SS.log`
  附到 issue 中。

---

## 构建与测试

需要 Python 3.9+。

```powershell
python -m pip install -r tools/requirements.txt   # lupa，用于运行 Lua 测试
python tests\run_tests.py                          # lint + 行为测试 + 打包检查
python tests\run_tests.py --only spec              # 只跑行为测试
python tools\build_release.py                      # 生成 dist\ObservationTimeUnlocker-v1.0.0.zip
python tools\build_release.py --check              # 校验压缩包与源码一致
```

压缩包是可复现构建：固定时间戳、排序、规范化权限，因此同一个提交总是产出完全相同的字节。
同时生成 `SHA256SUMS.txt`。

---

## 仓库结构

```text
.
├── Mod/ObservationTimeUnlocker/   # 真正进入游戏的内容
│   ├── enabled.txt
│   └── Scripts/
│       ├── main.lua               # 钩子、策略、写入计时器
│       ├── otu_session.lua        # 会话隐私、钩子安装
│       ├── config_defaults.lua    # 默认值（更新时被覆盖）
│       └── config.lua             # 你的设置（更新时保留）
├── legacy/v0.1-prototype/         # 最初的原型，仅作历史记录
├── docs/                          # 安装、配置、原理、测试、发布
├── tools/                         # 打包、lint、依赖
├── tests/                         # UE4SS 模拟、行为测试、运行器
├── dist/                          # 本地构建产物（不进 git）
└── Install-ObservationTimeUnlocker.ps1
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

本模组与本仓库由 AI 代理（DeepSeek Harness，模型 `deepseek-flash`）与人类作者协作完成：
代码结构、文档（含本中文翻译）、测试、安装脚本和发布准备由代理产出，原始想法、游戏访问权限与
验收由人类负责。Blueprint 事实来自为 `SizeScoreMod` 所做的分析。所有自动检查都可以用
[构建与测试](#构建与测试)中的命令复现。
