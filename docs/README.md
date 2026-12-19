# Lordrush 逆向资料

`com.s01.global` — Lordrush 1.11.6 (70)，Unity 2022.3.x + IL2CPP 塔防游戏。

## 先读这个

**[逆向报告.md](逆向报告.md)** —— 完整逆向结论，含：

1. 目标信息与运行环境
2. metadata 加密破解（XOR 密钥 `0x5345544E`）
3. 运行时反射通道（`il2cpp_*` 241 个 API 的用法与调用时机）
4. 类枚举结果（12,345 类 / 94 程序集）
5. 关键数据结构与实测偏移（HP / ATK / BattleTimeScale / ECS）
6. 反 Frida 机制（**attach 必超时，只能 spawn**）
7. 越狱检测（两套路径清单）
8. 踩坑清单（崩溃日志真实路径、TrollFools weak 加载静默跳过等）
9. 可复用代码
10. 当前进度与下一步

## 数据文件

| 文件 | 内容 |
|---|---|
| `lr_classes.txt` | 12,344 行全类表。格式 `程序集\|完整类名\|运行时指针` |
| `lr_dump.txt` | 1,329 行。HP / ATK / Unit / AttributeType / UnitBaseNewData 等完整字段与方法签名 |
| `lr_d2.txt` | 191 行。BaseTDGameMainLoop / TDGameContext / CoinData 等 |

运行时指针（第三列）每次启动都会变，只能用于当次会话定位；结构化信息（类名、字段名、偏移）是稳定的。

## 二进制与 metadata

体积原因不放进仓库，在 Release 里：

- `lr_unityfw.bin` — UnityFramework（102 MB）
- `lr_meta.dat` — 加密的 global-metadata.dat（12.9 MB）

## 关键偏移速查

```
HP  组件    +0x10 value   当前血量
            +0x14 last
            +0x18 maxHp   最大血量
            +0x1c oriMaxHp

ATK 组件    +0x10 value
            +0x14 oriValue

BattleTimeScale  +0x10 value   战斗速度（单字段，改完立即生效）
```

改血量必须同时改 `+0x10` / `+0x18` / `+0x1c`，否则下次受伤会被 `maxHp` 截断。

## 环境

| 项 | 值 |
|---|---|
| 越狱 | RootHide + libhooker |
| 设备 | iPhone 14,3 / iOS 15.1.1 / arm64 |
| 注入 | TrollFools（挂在 `AdjustSdk` 上，**weak 加载**） |

## 本仓库代码状态

`LRHook.m` 已按 Entitas 路线重写（2026-12-19，**未上机**）：

- 构造函数只写探针 `lrhook_loaded.txt` 和日志 `Documents/LRHook.log`；等 `UIApplicationDidBecomeActive` 才建窗口、起 1 秒主线程定时器
- 取上下文：`LaunchTDBattleScene._instance`（静态字段，不调 getter）→ `m_baseTdGameMainLoop` → `m_gamePools` → 类型名含 `TDGameContext` 的字段；退回 `Entitas.Contexts._sharedInstance`
- `GetEntities()` 遍历，`camp == 1`（eUC_Self，按枚举顺序推断）算我方，调 `ReplaceHP` / `ReplaceATK` / `ReplaceBattleTimeScale`
- 面板：我方血量（原版/锁满血/5倍/10倍）、我方攻击（原版/2/5/10倍）、敌人血量（原版/残血）、战斗速度（原版/1.5/2/3倍）
- 第一次进战斗会把主循环、Contexts 的字段和方法 dump 进日志，阵营分布也会记三次，用来核对推断

旧版无效的原因：构造函数里就建窗口（此时没有 UIWindowScene）；用 `FindObjectsOfType` 找 ECS 组件（永远 0 个，参数类型也不对）；不分敌我。
