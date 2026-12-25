# HNSM — HNS 自研比赛 / 游戏模式系统

[![Version](https://img.shields.io/badge/version-1.0.0%20Beta-orange.svg)](https://github.com/GTRhns/GTR-HNSM/releases)
[![AMXX](https://img.shields.io/badge/AMX%20Mod%20X-1.9%2F1.10-informational)](https://www.amxmodx.org/)
[![ReHLDS](https://img.shields.io/badge/ReHLDS-ReGameDLL-blueviolet)](https://github.com/rehlds/ReHLDS)
[![ReAPI](https://img.shields.io/badge/ReAPI-5.x-green)](https://github.com/rehlds/ReAPI)
[![License: GPL-3.0](https://img.shields.io/badge/license-GPL--3.0-blue.svg)](LICENSE)
![Author: LINNA](https://img.shields.io/badge/author-LINNA-blue.svg)

HNSM（Hide'n'Seek Match）是一套面向 Counter-Strike 1.6 躲猫猫（Hide'n'Seek）的自研比赛/游戏模式 AMXX 插件系统。它使用独立的核心库 `hnsm`，由 `hnsm_match` 提供比赛状态机、组队、选边、选图、报名、统计、训练、聊天、换图、管理员工具等模块，适合搭建多服务器共享 MySQL 的比赛服。

当前为 **1.0.0 Beta** 开源版：核心 `hnsm_match` 插件版本 2.0，其余模块跟随核心版本。本项目与 OpenHNS / `HnsMatchSystem` 是不同实现，不要同时加载两套比赛核心。

## 功能概览

- 回合制 HNS 比赛：匪徒（T，躲藏者）与警察（CT，寻找者），CT 抓光 T 获胜并换边，T 存活到回合时间结束获胜且不换边；队伍比分跟随逻辑队伍。
- 组队与开局流程：队长模式 / 刀局模式，选边、选图、等待玩家、准备/开局/暂停/继续/结束。
- 匹配报名与局种：`/signup`、`/sgmenu` 报名；娱乐局 / 赞助局 / 个人局 / 装逼局等局种参数；可选 MySQL 共享报名与积分。
- 赞助局（可选）：通过 `hns_gc` 原子接口做 GBIC 冻结、分成、结算、退款与老板观战；无 SQL/GC 提供方时停止相关流程并给出提示。
- 统计与排行：本场击杀、死亡、刀伤、当 T 回合、存活时间；CSV/历史记录、累计排行、可选 MySQL `/pts` 与 `/toppts`。
- 训练/热身：训练菜单、存点 `/cp`、回点 `/gc`/`/tp`、复活、多重闪光/烟雾、穿墙 `+hook` 自由飞。
- 聊天与语音：观察者/死人/队伍隔离、聊天防刷、可选队伍语音隔离。
- 换图与单图规则：`configs/hnsm/maps.ini` 地图池/分类，`configs/hnsm/maps/<map>.cfg` 单图规则，公共状态管理员换图。
- 管理工具：`/ad` 比赛管理菜单、`/mixban` / `/unmixban` 禁赛、玩家管理菜单、飞行手雷、出生点选择、队友穿透、预加速/FOG HUD、AI 测试机器人。
- 多语言：`data/lang/hnsm.txt` 提供中文（简体/繁体）、英文、俄文文本。

## 模块结构

### 核心与依赖插件

| 文件 | 说明 |
| --- | --- |
| `scripting/hnsm_match.sma` | 比赛核心与 `hnsm` 库提供者；状态机、组队、刀局、选边、选图、报名、赞助、统计接入、菜单、命令 |
| `scripting/include/hnsm.inc` | 核心库常量、native、forward 与通用辅助函数 |
| `scripting/include/hnsm/*.otc` | 核心子模块：`match_hook`、`match_live`、`match_signup`、`match_signup_menu`、`match_menu`、`match_kind`、`match_kind_settle`、`match_hub`、`match_voice`、`match_camera`、`match_natives` |
| `scripting/hnsm_training.sma` | 训练场、存点/回点、穿墙/钩子、投掷物 |
| `scripting/hnsm_stats.sma` | 单场/生涯统计、CSV/历史、Demo、可选 MySQL 积分排行 |
| `scripting/hnsm_social.sma` | 比赛聊天隔离、队伍聊天、聊天防刷、语音隔离、举报/规则 |
| `scripting/hnsm_tools.sma` | 地图列表/单图规则、队伍混合、AA、伤害显示、夜战等杂项工具 |
| `scripting/hnsm_staff.sma` | 比赛禁赛（`/mixban`、`/unmixban`） |
| `scripting/hnsm_prefog.sma` | 独立预加速速度/FOG/落地帧数 HUD（可不依赖核心单独使用） |
| `scripting/hnsm_spawn.sma` | 冻结/躲藏阶段 CT 按 `+use` 切换出生点 |
| `scripting/hnsm_fly.sma` | 最后一名 CT 的烟雾弹遥控传送 |
| `scripting/hnsm_semiclip.sma` | 队友穿透（ReAPI `RH_SV_AllowPhysent` + `FM_AddToFullPack`） |
| `scripting/HnsPlayerAdmin.sma` | 管理员玩家管理菜单（踢出/封禁/处死/拍打/换队等，需要 `HnsLanguage`） |
| `scripting/hnsm_aibot.sma` | 开发/测试用 AI 机器人控制台命令（可选） |

### 附带 include

- `scripting/include/hnsm.inc`、`hnsm_training.inc`：HNSM 自有接口。
- `scripting/include/colorchat.inc`：彩色聊天辅助（第三方/原有 include，保留原声明）。
- `scripting/include/hns_gc.inc`：GBIC/金币原子接口声明（需要外部 SQL 提供方，核心中用可选 native 过滤）。
- `scripting/include/hns_language.inc`：`HnsLanguage` 可选插件接口声明，仅 `HnsPlayerAdmin` 编译需要。

## 运行依赖

必需：

- AMX Mod X **1.9.x / 1.10.x**（含 `sqlx`、`fakemeta`、`hamsandwich`、`fun`、`engine`、`cstrike` 模块）
- ReHLDS + ReGameDLL_CS
- ReAPI **5.x**（`reapi` 模块；项目使用 ReAPI HookChain、`RH_SV_AllowPhysent` 等）
- `sqlx` 模块：`hnsm_match` 与 `hnsm_stats` 无条件 `#include <sqlx>`，服务器必须加载该模块；只有 `hnsm_sql 1` 时才连接 MySQL。
- 标准 AMXX include：`fakemeta_util.inc`、`reapi`、`sqlx`、`string` 等。

可选：

- `HnsLanguage.amxx`：提供 `HnsLang_Get` 等 native，`HnsPlayerAdmin` 和多语言菜单/语言切换需要。
- `HnsMatchSql.amxx` / HNS GC 提供方：提供 `hns_gc_sql_*` 及 `hns_sql_*`，用于报名积分、赞助局 GBIC 事务等；未加载时相关功能自动降级/提示，不会加载失败。
- `HnsMatchSkin`（库名 `hns_match_skin`）：公共菜单皮肤/模型功能；通过 native 过滤可选。
- 自定义音效：`sound/hns/match_*.wav`、`sound/match/start_*_cn/en/ru.wav` 等。`hnsm_match` 只在文件存在时 precache；仓库不包含私有音频素材，请放置自己的音效或删除对应 precache 调用。

> 注意：`hnsm_match.sma` 必须定义 `HNSM_CORE_PLUGIN`（源码中已定义），并最先加载以提供 `hnsm` 库；其余依赖核心的插件必须加载在它之后。

## 编译

使用 AMXX 1.9/1.10 的 `amxxpc`。仓库自带 `compile.sh`：

```sh
# 在 AMXX 的 scripting 目录执行，或把该目录作为参数传入
./compile.sh /path/to/amxmodx/scripting
```

脚本会把 `scripting/include/*.inc`、`scripting/include/hnsm/` 复制到编译器的 include 目录，并把 12 个插件编译到 `compiled/`：

```text
hnsm_match   hnsm_training   hnsm_stats    hnsm_social
hnsm_tools   hnsm_staff      hnsm_prefog   hnsm_spawn
hnsm_fly     hnsm_semiclip   HnsPlayerAdmin hnsm_aibot
```

也可以手动编译（以 `hnsm_match` 为例）：

```sh
cp -r scripting/include/* /path/to/amxmodx/scripting/include/
cp scripting/hnsm_match.sma /path/to/amxmodx/scripting/
cd /path/to/amxmodx/scripting
./amxxpc hnsm_match.sma -o compiled/hnsm_match.amxx
```

编译要求 `fakemeta_util.inc`、ReAPI includes、`sqlx.inc` 位于 AMXX 的 `scripting/include/`。`HnsPlayerAdmin.sma` 需要 `hns_language.inc`（仓库已附带编译用声明，运行时需要 `HnsLanguage` 插件）。

## 安装

1. 将 `scripting/include/` 下文件部署到 `addons/amxmodx/scripting/include/`，编译或部署 `compiled/*.amxx` 到 `addons/amxmodx/plugins/`。
2. 将 `data/lang/hnsm.txt` 部署到 `addons/amxmodx/data/lang/`。
3. 将 `configs/hns.cfg` 部署到 `addons/amxmodx/configs/hns.cfg`，将 `configs/hnsm/` 整个目录部署到 `addons/amxmodx/configs/hnsm/`。
4. 按 `configs/plugins-hnsm.ini` 的顺序把插件写入 `addons/amxmodx/configs/plugins.ini`（`hnsm_match.amxx` 必须第一）：

```ini
hnsm_match.amxx
hnsm_training.amxx
hnsm_stats.amxx
hnsm_social.amxx
hnsm_tools.amxx
hnsm_staff.amxx
hnsm_prefog.amxx
hnsm_spawn.amxx
hnsm_fly.amxx
hnsm_semiclip.amxx
; 可选
HnsPlayerAdmin.amxx
hnsm_aibot.amxx
```

5. 确保 `modules.ini` 已启用 `reapi` 和 `sqlx`；MySQL 只需要在 `hnsm_sql 1` 时配置。
6. 按需在 `amxx.cfg` / `server.cfg` 中 `exec` `configs/hnsm/tweaks.cfg`、`configs/hnsm/prefog.cfg`；地图列表写入 `configs/hnsm/maps.ini`，单图规则写入 `configs/hnsm/maps/<mapname>.cfg`（参考 `_example.cfg`）。
7. 不要与旧的 `hns.sma` 或 OpenHNS `HnsMatchSystem.amxx` 同时加载；同一张图只运行一套比赛核心。

## 配置说明

| 文件 | 用途 |
| --- | --- |
| `configs/hns.cfg` | HNS 基础参数：游戏名、计时、手雷、HUD、报名/局种参数等；由 `hnsm_match` 启动时执行 |
| `configs/plugins-hnsm.ini` | 推荐加载顺序 |
| `configs/hnsm/maps.ini` | 地图池与分类（`[default]` / `[skill]` / `[boost]`），每行 `map [category]` |
| `configs/hnsm/maps/_example.cfg` | 单图规则示例（复制为 `<mapname>.cfg`）：回合时间、冻结时间、手雷数量等 |
| `configs/hnsm/tweaks.cfg` | 最后 T 补给、出生点选择、夜战、飞行手雷、穿透等杂项 |
| `configs/hnsm/prefog.cfg` | 预加速 HUD 颜色、位置、阈值、默认显示 |
| `configs/hnsm/servers.ini` | `/menu` 转服列表，格式 `显示名|host:port`；仓库中为示例地址，请改成自己的服务器 |

### 可选 MySQL 配置

`hnsm_stats` 和报名/赞助模块读取以下 cvar（**不要把真实密码提交到仓库**）：

```cfg
// 在服务器私有配置里设置，不要提交到 Git
hnsm_sql 1
hnsm_sql_host "localhost"
hnsm_sql_user "hnsm"
hnsm_sql_pass "CHANGE_ME"
hnsm_sql_db "hns"
```

无 SQL 时保持 `hnsm_sql 0`，本地统计/历史仍写入 `addons/amxmodx/data/hnsm/`；赞助局 GBIC 事务需要外部 HNS GC/SQL 提供方。

## 常用命令与菜单

### 玩家

| 命令 | 说明 |
| --- | --- |
| `/menu`、`/sgmenu` | 主菜单 / 报名菜单 |
| `/signup`、`/unsignup`、`/signuplist` | 报名、取消报名、查看报名列表 |
| `/ct`、`/tt`、`/spec` | 切换阵营 / 观察者（依当前状态限制） |
| `/rules`、`/hnsquery`、`/recontrol`、`/rc` | 规则、服务器信息、控制/举报入口 |
| `/stats`、`/last`、`/rank`、`/top`、`/rounds`、`/timers` | 单场/历史/排行/回合/计时信息 |
| `/pts`、`/toppts` | SQL 积分与排行（`hnsm_sql 1` 时） |
| `/training`、`/train` | 打开训练菜单（存点、回点、穿墙、投掷物等） |
| `/cp`、`/gc`、`/tp`、`/nc` | 存点、回点、传回点、穿墙切换 |
| `/pf`、`/pre`、`/prefog`、`/showpre`、`/showspeed` | 预加速/FOG 设置与显示开关 |
| `/fly`、`/satchel` | 飞行手雷状态 |
| `/playermenu` | 管理员玩家管理菜单（`HnsPlayerAdmin`） |

### 管理员

| 命令 | 说明 |
| --- | --- |
| `/ad` | 比赛管理菜单（开局、暂停、换边、重开、局种、换图、参数等） |
| `/pause` | 暂停/继续（按权限与比赛状态） |
| `/rr`、`/sx` | 重开当前回合 |
| `/sgopen`、`/sgclose`、`/sgstart`、`/sgrebal`、`/sgreset` | 报名开关/开始/重平衡/重置 |
| `/mixban`、`/unmixban` | 比赛禁赛/解禁 |
| `/maps`、`/bld`、`/blend`、`/specall`、`/ttall`、`/ctall` | 地图列表/队伍操作 |
| `/aa10`、`/aa100`、`/aa255`、`/showdmg` | AA 设置与伤害显示 |
| `hns_playermenu` | 玩家管理菜单入口（`HnsPlayerAdmin`） |
| `hnsm_bot_add`、`hnsm_bot_kick`、`hnsm_bot_move`、`hnsm_bot_stop`、`hnsm_bot_info`、`hnsm_bot_boost`、`hnsm_bot_input`、`hnsm_bot_lj`、`hnsm_bot_bhop`、`hnsm_bot_stuck_relief` | AI 测试机器人控制台命令（需要 RCON） |

## 目录结构

```text
GTR-HNSM/
├── README.md
├── LICENSE
├── compile.sh
├── configs/
│   ├── hns.cfg
│   ├── plugins-hnsm.ini
│   └── hnsm/
│       ├── maps.ini
│       ├── prefog.cfg
│       ├── tweaks.cfg
│       ├── servers.ini
│       └── maps/_example.cfg
├── data/lang/hnsm.txt
└── scripting/
    ├── *.sma
    └── include/
        ├── *.inc
        └── hnsm/*.otc
```

## 许可与致谢

本项目以 **GNU General Public License v3.0** 发布，详见 `LICENSE`。

- `hnsm_match` 原作者署名保留为 **Linna**；`HnsPlayerAdmin` 基于 14lukas14-admin-menu 改写，作者栏保留 **GTR**。
- `colorchat.inc` 来自原 AMXX 社区 include（作者 Numb），保留原声明。
- HNSM 是独立实现，不包含 OpenHNS / `HnsMatchSystem` 源码；不要将两套核心同时运行。

> 开源仓库不包含任何生产服务器 IP、RCON 密码、数据库账号密码、真实 SteamID 白名单、`users.ini`、日志、私有模型/贴图或音频素材；示例配置中的地址与账号均为占位。
