# 配置

**语言：** [Русский](CONFIG.md) · [English](CONFIG.en.md) · **中文**

## 配置文件位置

```text
Mods\ObservationTimeUnlocker\Scripts\config.lua           <- 你的设置（更新时保留；不存在时首次启动自动创建）
Mods\ObservationTimeUnlocker\Scripts\config_defaults.lua  <- 默认值（更新时被覆盖）
```

更新时 `config_defaults.lua` 会被整体替换，因此新增的键会自动出现。`config.lua` 永远
不会被覆盖：那里放你的覆盖值；如果文件不存在（新发布包中不含该文件），模组会在首次启动
时自动创建。`config.lua` 中没有的键，使用 `config_defaults.lua` 中的值。

`config.lua` 是一个普通的 Lua 文件，必须返回一个表：

```lua
return {
    target_wait = 3,
    debug_log = true,
}
```

`config.lua` 中的语法错误不会让模组崩溃：该文件会被忽略，日志中会出现
`config.lua failed to load and was ignored: ...`，模组按默认值运行。如果发生这种情况，
检查逗号和引号。

修改在下次加载脚本时生效：重启游戏或重载模组之后。没有热重载。

`enabled = false` 也是如此：它不是“即时关闭”。加载时就被禁用的脚本不写入计时器，也
不保留回滚记录，因此不会恢复已经缩短的值。只有重启游戏才能恢复默认值：符合条件的大厅
中开启新回合不会重置缩短后的计时器。

## 配置项

| 键 | 类型 | 默认值 | 允许值 | 作用 |
| --- | --- | --- | --- | --- |
| `enabled` | boolean | `true` | `true` / `false` | 总开关。为 `false` 时不写入计时器、也不恢复；在下次脚本加载时生效 |
| `target_wait` | number | `0` | `0` 到 `3600`（含）之间的数字 | 写入 `ChickenHunterWait` 的值（秒） |
| `require_private_session` | boolean | `true` | `true` / `false` | 要求私有且允许模组的会话 |
| `allow_unverified_session` | boolean | `false` | `true` / `false` | 允许在完全无法检查会话（没有在线会话或子系统）且网络模式确认为 `NM_Standalone` 的离线游戏中使用。listen 主机、专用服务器、客户端和读不到的模式都会被跳过；不会绕过拒绝 |
| `restore_on_exit` | boolean | `true` | `true` / `false` | 会话不再符合条件时写回原值；`false` 时丢弃记录并保留缩短后的值，直到游戏本身（新世界/GameMode）或其他写入者修改它 |
| `debug_log` | boolean | `false` | `true` / `false` | 在 `UE4SS.log` 中输出详细的策略判断日志 |

校验规则：除 `target_wait` 外的键都会转成 boolean。需要显式开启的选项
（`allow_unverified_session`、`debug_log`）只有在严格等于 `true` 时才生效，否则为
`false`；`enabled`、`require_private_session` 和 `restore_on_exit` 在类型错误时回退到
`true`，因为这是安全的默认值。`target_wait` 必须是 **有限** 数字，范围 `0` 到 `3600`
（含）。负数、`NaN`、无穷大和大于 `3600` 的数字会回退到 `0` 并在日志中提示 —— 模组
绝不会把无效值写进游戏计时器。游戏 4.4.0 以整秒存储等待时间，模组会向下取整，
例如把 `2.9` 写为 `2`。如果游戏字段使用浮点数，模组会保留引擎支持的精度。
恢复时，当前值必须与模组写入后读回的值完全相等。

## 示例

### 缩短而不是取消等待

```lua
return {
    target_wait = 3,
}
```

`0` 取消等待，小于原值的数字会缩短等待，大于原值的数字会延长等待（例如原值为
`45` 时，`target_wait = 300` 会推迟回合开始）。

### 单人（standalone）游戏

在单人对局中，会话子系统可能不可用，隐私检查会如实返回“未知”。默认情况下这意味着
“不干预”。要让模组在这种情况下工作：

```lua
return {
    allow_unverified_session = true,
}
```

该选项只接受**完全**无法检查的会话：没有在线会话或子系统。此外还会按 Unreal 的
`ENetMode` 检查网络模式：`0` 为 `NM_Standalone`，`1` 为 `NM_DedicatedServer`，
`2` 为 `NM_ListenServer`，`3` 为 `NM_Client`。只有确认的 `0` 可以使用；客户端、
专用服务器、小数和未知模式都会被跳过。

`NM_ListenServer`（`2`）**不会**被接受。它只能说明这台机器是房主，LAN 游戏和在线
大厅都可能是这样，而模组在该状态下没有可靠的 LAN 标志（`bIsLANMatch` 位于恰好读不到
的会话设置中）。因此这种主机被跳过，而不是被猜测。

如果会话中读到了显式拒绝（`IsPrivate = false` 或 `SearchTag_37` 标记），该选项不会
生效 —— 公开大厅和禁止模组的大厅仍然不可用。

> 请只在你能控制参与者的场合启用。这个标志不应成为绕过在线游戏隐私检查的手段。

### 禁用但保留文件

```lua
return {
    enabled = false,
}
```

下次加载脚本时模组不会写入计时器。它也不会恢复已经缩短的值：加载时就被禁用的脚本什么都
不写，也没有回滚记录。只有重启游戏才能恢复默认值。

### 诊断

```lua
return {
    debug_log = true,
}
```

日志中会出现类似的行：

```text
[ObservationTimeUnlocker] Chicken hunter wait 45 -> 0 (private session with mods permitted)
[ObservationTimeUnlocker:debug] not applying: session is not private
[ObservationTimeUnlocker:debug] not applying: not Chicken mode
[ObservationTimeUnlocker:debug] unverified standalone session accepted: online session subsystem unavailable
[ObservationTimeUnlocker:debug] left target state (not Chicken mode); timer changed externally (12), not restored
```

第一行是经过验证的应用（即使有 `loaded` 行，缺少这一行也说明计时器没有被修改）。其余
行说明为什么跳过回合，或者为什么没有恢复（有人在模组之后改过它，或者字段读不到 —— 此时
回滚记录会保留，并在下一个钩子上重试）。

日志中的 `hook unavailable ...` 表示游戏没有找到 Blueprint 函数（通常是更新之后），
而 `Update failed: ...` 表示属性写入或读取失败。被拒绝的写入会在后续符合条件的钩子上
重试。

## 模组会修改游戏中的什么

只修改一个属性：`BP_GameMode_cLeon_C.ChickenHunterWait`。它属于服务端，所以在多人游戏中
只需要在房主端安装模组。客户端收到的是普通的回合同步状态 —— 在客户端安装既没必要也不起作用。

模组记录的是引擎实际保存的值，恢复时通过读回验证；如果读取
失败，回滚记录会保留，并在下一个符合条件的钩子上重试恢复。由外部修改的值（大厅界面、
地图设置、其他模组）在恢复时不会被覆盖。

## 与其他模组共存

本模组的设置与 `SizeScoreMod` 及其他模组完全独立：自己的配置文件、自己的键、自己的命名空间。
两者同时安装时，各自只读取自己的 `config.lua`。

计时器本身则是另一回事。如果另一个模组也写 `ChickenHunterWait`，最后写入的值会生效：
在符合条件的大厅里，本模组会在每个钩子上重新写入自己的值。不要同时运行两个管理同一计时器的
模组。

如果你安装过 `legacy/v0.1-prototype` 中的原型，请删除它：它会盲目写入计时器，可能与当前版本冲突。
