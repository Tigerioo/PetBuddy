# PetBuddy · 猎宠管家 — 设计规划文档

> 面向《魔兽世界：无限》（WoW: Forever，Interface `16001`）的独立双形态猎人宠物助手：
> **轻量随行管家条（PetDock） + 黑曜工坊级 4-Tab 全能工作台**。

---

## 1. 产品定位与核心原则

1. **双形态并存（随行 + 深度）**：
   - **随行层（PetDock）**：极简悬浮条，解决猎人每分钟都要面对的高频痛点——快乐度监控、防误喂 Buff 烹饪的智能一键喂食、忠诚度与训练点、进本低吼防社死警示、缺宠/缺粮提醒。
   - **工作台层（MainFrame · 4 Tab）**：黑曜金（Obsidian Forge）独立窗口，提供完整的**技能缺口与抓宠导航、离线兽栏档案与训练点模拟器、19 家族图鉴与团本冲突指南、无限服属性继承计算器与一键宠物宏**。
2. **独立插件路线，零强依赖**：
   - 自带黑曜金主题、小地图图标、`AddonCompartment` 入口与 `/pb`、`/petbuddy` 斜杠命令。
   - 可选平滑桥接 `Polestar_Nav` / `TomTom` / 暴雪原生 `C_Map.SetUserWaypoint` 导航打点；无任何第三方插件时仍可 100% 独立运行。
   - 非猎人职业加载后第一时间早退，零常驻事件与 UI 负担。
3. **100% 权威数据源驱动（零手编业务数据）**：
   - 所有家族属性、技能等级、教学野兽坐标、攻速、食性食物数据均由 `tools/build_pet_db.py` 从权威上游自动融合生成，严禁手工杜撰。

---

## 2. 权威数据源融合管道（`tools/build_pet_db.py`）

| 数据域 | 权威数据源 | 产出文件 |
|---|---|---|
| **19 宠物家族**（ID、中英文名、食性位掩码、图标 FileID、被动血/甲/伤修正、可学技能） | Blizzard `wago.tools` Forever `1.60.1.71309` DB2 (`CreatureFamily` enUS/zhCN, `SpellEffect`, `SpellName` zhCN) + 本地 `wowsims-forever/sim/hunter/pet_families_auto_gen.go` | `PetBuddy/Data/Families.lua` |
| **全宠物技能与各等级参数**（主动/被动、训练师 vs 野外、需求等级、训练点消耗、SpellID、官方中文名） | Petopia Forever (`wow-petopia.com/forever/abilities.php`) + `wowsims-forever/sim/hunter/spell_data_auto_gen.go` + `wago.tools` `SpellName` zhCN / `SpellMisc` | `PetBuddy/Data/PetSkills.lua` |
| **537 只教学野兽 + 663 只攻速野兽（含坐标与官方中文名）** | Petopia Forever (`abilities.php`, `attackspeed.php`) + 本地 `Polestar_Codex` (`Npcs1-3.lua`, `Rares1.lua`, `Zones1.lua`) + 本地 `Polestar_zhCN/Names.lua` + `BaiYunFeiQuestieCN` | `PetBuddy/Data/TameSources.lua` |
| **全量宠物食物库（6/8 食性、物品等级、需求等级、Buff 烹饪保护）** | Blizzard `wago.tools` Forever `1.60.1.71309` DB2 (`Item.ItemPetFoodID`, `ItemSparse` zhCN, `ItemPetFood` zhCN) + `wowsims-forever/assets/database/db.json` (`consumables` 识别高价值增益料理) | `PetBuddy/Data/FoodDB.lua` |
| **属性继承公式**（`Hunter Pet Scaling 415429`） | 本地 `wowsims-forever/sim/hunter/pets.go` 实测代码（EV-0070 / EV-0072 / EV-0074 / EV-0187） | `PetBuddy/Systems/ScalingCalc.lua` |

---

## 3. 无限服 `16001` 合规与安全设计

1. **零 `_G.os` 依赖**：时间全部走 `GetServerTime()` / `time()` / `date()` + 纯数学回退；单元测试显式置空 `_G.os = nil` 验证。
2. **Secret Value 防护（`Core/Safe.lua`）**：所有单位/光环/聊天/Tooltip 返回值必须先经过 `issecretvalue()` + `Safe.readable()` 守卫，战斗中遇到受保护值优雅降级，绝不抛 Lua Taint 异常。
3. **战斗锁与安全按钮（`InCombatLockdown`）**：
   - `PetDock` 一键喂食按钮使用 `SecureActionButtonTemplate`，`type1="macro"` + `macrotext1="/cast 喂养宠物\n/use item:<id>"`。
   - 仅在非战斗状态刷新宏属性；若战斗中背包食物变动，置脏标记并在 `PLAYER_REGEN_ENABLED` 自动重绑。
   - 进本低吼检测只做高亮警示与脱战一键关低吼（`ToggleSpellAutocast` 严禁战斗中调用）。
4. **中文零方块渲染规范**：全 UI 文本严格使用中文汉字、数字及安全 ASCII（如 `[已学]`、`[缺]`、`×`），绝不使用 `ARKai_T.ttf` 缺失的 Unicode 符号（如 `✓`/`★`）；所有 FontString 锚点成对书写（`TOPLEFT`+`TOPRIGHT` 或 `LEFT`+`RIGHT`）。

---

## 4. 模块架构

```text
PetBuddy/
├── PetBuddy/
│   ├── PetBuddy.toc              # ## Interface: 16001, 16000, 11508
│   ├── Bindings.xml              # category="PetBuddy" 快捷键绑定（喂食/主面板）
│   ├── Init.lua                  # 非猎人早退守卫 + 生命周期引导 + /pb 斜杠命令
│   ├── Core/
│   │   ├── Safe.lua              # issecretvalue / InCombatLockdown / SafeCall 原语
│   │   ├── Compat.lua            # 16001 API 适配、时间/位掩码、导航桥接（Polestar/TomTom/Waypoint）
│   │   └── DB.lua                # SavedVariables（账号 + 角色）初始化、事件总线与自学习库
│   ├── Data/                     # 100% 由 tools/build_pet_db.py 自动生成
│   │   ├── Families.lua          # 19 家族官方数据、血甲伤系数、食性掩码、团本协同元信息
│   │   ├── PetSkills.lua         # 全技能等级、SpellID、需求等级、训练点消耗、学习途径
│   │   ├── TameSources.lua       # 教学野兽 + 攻速野兽（NPC ID、zhCN名、地图、坐标、攻速）
│   │   └── FoodDB.lua            # 全量宠物食物（食性ID、物品等级、需求等级、增益料理标记）
│   ├── Systems/
│   │   ├── FoodAdvisor.lua       # 背包扫描、食性匹配、增益料理保护、选粮打分、喂食宏生成
│   │   ├── SkillTracker.lua      # 训练野兽 UI 扫描 + 聊天学技能监听 + 缺口推荐与距离排序
│   │   ├── StableCache.lua       # 兽栏离线快照、空位预警、训练点试算引擎
│   │   ├── GuardWatcher.lua      # 进本低吼 / 缺宠 / 掉快乐 / 缺粮哨兵
│   │   ├── TooltipScanner.lua    # 野兽鼠标提示增强 + 【野兽知识】自学习增量入库
│   │   ├── ScalingCalc.lua       # 无限服 Hunter Pet Scaling (415429) 属性继承实时换算
│   │   └── MacroPresets.lua      # 8 个无限服猎人宠物合规宏一键写入
│   └── UI/
│       ├── Theme.lua             # Obsidian Forge 黑曜金设计系统
│       ├── PetDock.lua           # 轻量随行管家条（安全喂食按钮 + 哨兵灯条）
│       ├── MainFrame.lua         # 4-Tab 全能工作台（技能导航 / 离线兽栏 / 19家族图鉴 / 继承与宏）
│       └── MinimapButton.lua     # 小地图按钮 + AddonCompartment 回调
├── tools/
│   └── build_pet_db.py           # 一键可复现权威数据 ETL 生成脚本
├── scripts/
│   ├── deploy.sh                 # 建立/校验无限服客户端 AddOns 软链
│   └── package.sh                # 打包发布 ZIP
└── tests/
    └── test_petbuddy.lua         # LuaJIT 离线回归测试（含 _G.os=nil 与 Secret Value 注入）
```
