# PetBuddy · 猎宠管家（《魔兽世界：无限》Interface `16001`）

面向《魔兽世界：无限》（WoW: Forever / `1.60.1`）的独立双形态猎人宠物助手：**轻量随行管家条（PetDock） + 黑曜工坊级 4-Tab 全能工作台**。

---

## 核心特性

1. **轻量随行管家条（`PetDock`）**
   - 实时监控出战宠物快乐度（绿 125% / 黄 100% / 红 75%）、忠诚度、剩余训练点与低吼自动施放状态。
   - **防误喂智能一键喂食**（`SecureActionButtonTemplate`，支持按键绑定）：基于暴雪 `1.60.1.71309` 官方 `ItemPetFoodID` 数据库匹配食性与宠物等级差，自动跳过 106 种高价值增益烹饪与自定义黑名单，优先消化法师魔法食物与廉价零散口粮；战斗中严守 `InCombatLockdown`，脱战自动重绑。
   - **防社死哨兵警示条**：进 5 人本 / 团本忘关【低吼】立即高亮警示（脱战可一键点击关闭），同时覆盖宠物阵亡、未召宠、掉快乐、余粮告急提醒。

2. **黑曜工坊 4-Tab 全能工作台（`/pb` 或小地图图标）**
   - **Tab 1 · 技能与抓宠**：自动同步【训练野兽】窗口、宠物法术书与聊天学技能提示，结合当前角色等级与出战家族计算缺失技能，按“野外优先 > 非稀有 > 非精英 > 距离最近”推荐教学野兽，一键导航打点（兼容原生地图路径点、`TomTom`、`Polestar`）。
   - **Tab 2 · 兽栏与加点**：对话兽栏管理员自动缓存全兽栏离线档案与空位预警（抓教学怪前防满槽白跑），内置无限服训练点（`等级 × (忠诚 - 1)`）分配试算模拟器。
   - **Tab 3 · 19 家族图鉴**：完整收录无限服 `1.60.1` 全部 19 个家族（含新增**狐狸**、**熔岩犬**），精准展示官方伤害/护甲/生命修正、食性、可学主动技能与团本 Buff/Debuff 协同冲突说明。
   - **Tab 4 · 继承与宏**：按 `Hunter Pet Scaling (415429)` 官方实测公式实时换算当前装备宠物继承数值（耐力/护甲/攻强/暴击/命中/法术命中/精准），附带 8 个无限服猎人宠物合规宏一键写入与管家设置。

3. **野兽鼠标提示增强 + 【野兽知识】自学习采集**
   - 指向野外野兽直接展示可驯服家族、原生攻速（标注豹科 1.0/1.2 极速）及携带技能 `[已学]/[未学]` 状态。
   - 脱战对无限服新怪施放【野兽知识】自动将坐标与技能入库本地 `PetBuddyDB.discoveredNPCs`。

---

## 权威数据源（零手编数据）

所有静态数据均由 `tools/build_pet_db.py` 自动融合生成：
- **Blizzard WoW: Forever `1.60.1.71309` DB2**（`wago.tools`：`CreatureFamily`、`Item`/`ItemSparse`/`ItemPetFood`/`ItemEffect`、`SpellName`/`SpellEffect`/`SpellMisc`、`UiMap`）
- **Petopia Forever**（`wow-petopia.com/forever/`：32 项技能等级/训练点/教学野兽 + 661 只原生攻速）
- **本地 `wowsims-forever`**（19 家族 Passive/Abilities SpellID + `Hunter Pet Scaling 415429` 公式 + 团本消耗品列表）
- **本地 `Polestar_Codex` + `Polestar_zhCN` + `BaiYunFeiQuestieCN`**（野外精确 `uiMapID` 坐标、稀有/精英标志、官方简体中文名）

---

## 开发与部署

```bash
# 1. 重新融合生成权威 Lua 数据表
python3 tools/build_pet_db.py

# 2. 运行离线回归测试（含 _G.os=nil 与 Secret Value 注入）
/opt/homebrew/bin/luajit tests/test_petbuddy.lua

# 3. 软链部署到本机无限服客户端
./scripts/deploy.sh

# 4. 打包发布 ZIP
./scripts/package.sh
```
