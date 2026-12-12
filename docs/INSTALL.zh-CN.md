# 安装

**语言：** [Русский](INSTALL.md) · [English](INSTALL.en.md) · **中文**

## 安装前的准备

| 组件 | 检查方式 |
| --- | --- |
| MECCHA CHAMELEON | 存在 `<Steam>\steamapps\common\MECCHA CHAMELEON` 目录 |
| UE4SS 4.0.0 | `<游戏目录>\Chameleon\Binaries\Win64\ue4ss\UE4SS.dll` |
| UE4SS 代理加载器 | `PenguinHotel-Win64-Shipping.exe` 旁边存在 `dwmapi.dll`、`winmm.dll` 或 `xinput1_3.dll` |

没有 `UE4SS.dll` 就没有必要安装本模组：它根本不会加载。UE4SS 本身的安装不在本仓库范围内。

模组目录的准确路径：

```text
<游戏目录>\Chameleon\Binaries\Win64\ue4ss\Mods\
```

在 UE4SS 4.x 中，`Mods` 文件夹位于 `ue4ss` **内部**，而不是与 `UE4SS.dll` 同级。如果你的
目录结构是 `Win64\Mods`，请把模组放到 `mods.txt` 实际所在的位置。

发布包中的 `INSTALL.txt` 提供了这些步骤的简短版本，无需打开仓库即可安装。

## 从发布包安装

1. 关闭游戏。
2. 解压压缩包。其中包含 `INSTALL.txt`、`LICENSE`，以及 `ObservationTimeUnlocker`
   文件夹（`Scripts\` 下有三个文件）。
3. 把 `ObservationTimeUnlocker` 文件夹复制到
   `<游戏目录>\Chameleon\Binaries\Win64\ue4ss\Mods\`。
4. 打开 `Mods\mods.txt`，加入一行：

   ```text
   ObservationTimeUnlocker : 1
   ```

   建议放在 `; Built-in keybinds, do not move up!` 注释之前，与其他模组的做法一致。
5. 保存文件，使用不带 BOM 的普通编码即可。

包含多个模组的 `mods.txt` 示例：

```text
WhistleMinimap : 1
ObservationTimeUnlocker : 1

; Built-in keybinds, do not move up!
Keybinds : 1
```

行顺序无关紧要，但模组名区分大小写，必须与文件夹名完全一致。

预期结果：

```text
<游戏目录>\Chameleon\Binaries\Win64\ue4ss\Mods\
└── ObservationTimeUnlocker\
    └── Scripts\
        ├── config_defaults.lua
        ├── config.lua              # 不存在时首次启动自动创建
        ├── main.lua
        └── otu_session.lua
```

压缩包中没有 `enabled.txt`，也没有 `Scripts/config.lua`：对手动安装来说，唯一的启用方式
是 `mods.txt` 中的 `ObservationTimeUnlocker : 1`，而 `config.lua` 由模组在首次启动时
自行创建。

## 如何启用和禁用

- **启用。** 对从发布包安装的模组来说，只有 `mods.txt` 中的
  `ObservationTimeUnlocker : 1` 能启用它。这种安装方式没有其他启用途径。
- **禁用。** 把该行改成 `ObservationTimeUnlocker : 0`（或删除该行）；文件夹可以保留。
  从压缩包复制来的文件夹没有 `enabled.txt`，所以 `: 0` 确实能禁用模组。
- **关于 `enabled.txt` 的重要说明。** 如果模组文件夹来自模组管理器并包含
  `enabled.txt`，UE4SS 会无视 `mods.txt` 直接加载模组：`: 0` 无法阻止它。请删除
  文件夹或该文件。
- **Thunderstore / 模组管理器。** 启用和禁用由管理器控制：它自己创建和删除
  `enabled.txt`。这种安装方式不需要修改 `mods.txt`。

## 安装后的检查

1. 启动游戏。
2. 打开 `<游戏目录>\Chameleon\Binaries\Win64\ue4ss\UE4SS.log`。
3. 找到 `[ObservationTimeUnlocker] v1.0.1 loaded` —— 这仅表示脚本已启动，此时钩子还
   未安装；这一行本身不能证明计时器已被应用。
4. 创建一个**私有**且允许模组的大厅，选择 **Chicken** 模式并开始回合。
5. 日志中应出现类似
   `Chicken hunter wait N -> 0 (private session with mods permitted)` 的行，狩猎应立即开始。

## 不生效时

| 现象 | 原因与处理 |
| --- | --- |
| 日志中完全没有模组的行 | 模组没有在 `mods.txt` 中启用、文件夹名不匹配，或放错了 `Mods` 目录 |
| 只有 `loaded`，没有修改计时器的记录 | 你不是房主、模式不是 Chicken，或会话是公开的/禁止模组的。设置 `debug_log = true` 后日志会写出原因（`not applying: ...`） |
| 出现 `hook unavailable ...` | 游戏没有暴露对应的 Blueprint 函数：可能是更新后的另一个版本。请把日志附到 issue |
| 出现 `Update failed: ...` | 属性写入或读取失败（字段被保护或已改名）。写入会在后续钩子上重试；如果一直失败，请把日志附到 issue |
| 出现 `ChickenHunterWait is missing or unreadable ...` | 找不到或无法读取该字段。通常是游戏更新；请把日志附到 issue |
| 大厅符合条件，但计时器没有变化 | 可能有另一个模组也在写 `ChickenHunterWait`：最后写入者覆盖先前的值。不要同时运行两个管理同一计时器的模组 |
| 安装脚本找不到游戏 | 安装脚本只存在于仓库副本中。传入 `-GameDir '<游戏目录>'` |
| 安装脚本提示游戏正在运行 | 完全关闭游戏，包括 `PenguinHotel-Win64-Shipping` 进程 |
| 复制时出现 `Access denied` | 游戏仍占用文件，或游戏目录受保护。关闭游戏，必要时以管理员身份运行 PowerShell |
| 之前能用，游戏更新后失效 | Blueprint 属性名可能已改变。查看 `UE4SS.log`，更新模组或提交 issue |

## 从仓库副本安装（安装脚本）

安装脚本不在发布包中：它面向仓库副本，脚本旁边需要有
`Mod\ObservationTimeUnlocker`。请在仓库根目录运行：

```powershell
# 自动查找游戏
.\Install-ObservationTimeUnlocker.ps1

# 装了多份游戏，或自动查找失败时
.\Install-ObservationTimeUnlocker.ps1 -GameDir 'D:\SteamLibrary\steamapps\common\MECCHA CHAMELEON'
```

脚本会做什么：

1. 通过注册表和 `steamapps\libraryfolders.vdf` 找到 Steam 库。
2. 选择已经装好 UE4SS 的游戏副本（如果有多份符合条件的，会给出提示）。
3. 游戏正在运行时拒绝执行，因为已加载的文件无法替换。
4. 检查 `UE4SS.dll` 与代理加载器。
5. 把 `Mod\ObservationTimeUnlocker` 复制到 `Mods\`，更新时保留你的
   `Scripts\config.lua`。
6. 备份 `mods.txt`，并加入 `ObservationTimeUnlocker : 1`。

如果 PowerShell 执行策略阻止运行：

```powershell
powershell -ExecutionPolicy Bypass -File .\Install-ObservationTimeUnlocker.ps1
```

## 多份游戏副本

有些玩家装了两份游戏（例如一份在 `C:`，另一份在 `D:` 的库里），但只有一份装了 UE4SS。
安装脚本会优先选择同时具备 `UE4SS.dll` 和可用代理加载器的那一份；如果有多份符合条件，
会列出并选择第一份。可以显式指定：

```powershell
.\Install-ObservationTimeUnlocker.ps1 -GameDir '<你实际启动的那一份>'
```

模组必须装在**你实际启动**的那份游戏里。

## 卸载

手动卸载：删除 `Mods\ObservationTimeUnlocker` 文件夹，并从 `mods.txt` 中删掉
`ObservationTimeUnlocker : N` 行。如果文件夹来自模组管理器，不要忘记 `enabled.txt`：
只要它存在，模组就会无视 `mods.txt` 加载。

从仓库副本安装的话：

```powershell
.\Install-ObservationTimeUnlocker.ps1 -Uninstall
```

脚本会把你的 `config.lua` 保存为 `ObservationTimeUnlocker.config.lua.bak`；如果该文件夹中有
`mods.txt`，还会在其中留下 `ObservationTimeUnlocker : 0`。它会选择实际包含模组的那个 `Mods`
布局，并只修改同一文件夹中的 `mods.txt`。如果两个布局都包含模组副本，脚本不会做任何修改，
而是报告两个路径并要求指定目标：`-ModsDir '<Mods 文件夹路径>'`。

**不要删除** `UE4SS.dll`、代理加载器、`mods.txt` 和 `shared` 文件夹 —— 它们属于加载器和其他模组。
