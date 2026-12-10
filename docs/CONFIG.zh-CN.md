# 配置

**语言：** [Русский](CONFIG.md) · [English](CONFIG.en.md) · **中文**

## 配置文件位置

```text
Mods\ObservationTimeUnlocker\Scripts\config.lua           <- 你的设置（更新时保留）
Mods\ObservationTimeUnlocker\Scripts\config_defaults.lua  <- 默认值（更新时被覆盖）
```

更新时 `config_defaults.lua` 会被整体替换，因此新增的键会自动出现。`config.lua` 永远不会被
覆盖：那里放你的覆盖值。`config.lua` 中没有的键，使用 `config_defaults.lua` 中的值。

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

修改在下次加载脚本时生效，也就是重启游戏之后。没有热重载。

## 配置项

| 键 | 类型 | 默认值 | 允许值 | 作用 |
| --- | --- | --- | --- | --- |
| `enabled` | boolean | `true` | `true` / `false` | 总开关。为 `false` 时写回原计时器并停止写入 |
| `target_wait` | number | `0` | `>= 0`，不能是 `NaN` | 写入 `ChickenHunterWait` 的值（秒） |
| `require_private_session` | boolean | `true` | `true` / `false` | 要求私有且允许模组的会话 |
| `allow_unverified_session` | boolean | `false` | `true` / `false` | 允许在无法检查会话时工作（单人、LAN） |
| `restore_on_exit` | boolean | `true` | `true` / `false` | 离开目标状态时写回原值 |
| `debug_log` | boolean | `false` | `true` / `false` | 输出详细的策略判断日志 |

校验规则：需要显式开启的选项（`allow_unverified_session`、`debug_log`）只有在严格等于
`true` 时才生效，否则为 `false`。`enabled`、`require_private_session` 和 `restore_on_exit`
在类型错误时会回退到 `true`，因为这是安全的默认值。`target_wait` 若不是非负数字，会回退到
`0` 并在日志中提示 —— 模组绝不会把无效值写进游戏计时器。

## 示例

### 缩短而不是取消等待

```lua
return {
    target_wait = 3,
}
```

### 单人游戏或 LAN

在单人对局和局域网中，会话子系统可能不可用，隐私检查会如实返回“未知”。默认情况下这意味着
“不干预”。要让模组在这种情况下工作：

```lua
return {
    allow_unverified_session = true,
}
```

> 请只在你能控制参与者的场合启用。在公开大厅中，计时器会对所有人改变。

### 禁用但保留文件

```lua
return {
    enabled = false,
}
```

模组仍会加载，如果已经修改过计时器就写回原值，然后停止写入。

### 诊断

```lua
return {
    debug_log = true,
}
```

日志中会出现类似的行：

```text
[ObservationTimeUnlocker:debug] not applying: session is not private
[ObservationTimeUnlocker:debug] not applying: not Chicken mode
[ObservationTimeUnlocker:debug] left target state (not Chicken mode); timer changed externally (12), not restored
```

前两行说明为什么跳过该回合；第三行说明为什么没有写回原值（模组之后有人改过它）。

## 模组会修改游戏中的什么

只修改一个属性：`BP_GameMode_cLeon_C.ChickenHunterWait`。它属于服务端，所以在多人游戏中
只需要在房主端安装模组。客户端收到的是普通的回合同步状态 —— 在客户端安装既没必要也不起作用。

## 与其他模组共存

本模组的设置与 `SizeScoreMod` 及其他模组完全独立：自己的配置文件、自己的键、自己的命名空间。
两者同时安装时，各自只读取自己的 `config.lua`。

如果你安装过 `legacy/v0.1-prototype` 中的原型，请删除它：它会盲目写入计时器，可能与当前版本冲突。
