# 借调盟友事务官 (Borrow Allied Agents)

把盟友军队中的事务官（英雄）直接“借调”到玩家派系：选中盟友军队后，每个事务官兵牌上方会出现一个「借调」按钮，点击消耗臣道点数并把该事务官转到玩家派系。

## 费用

| 情况 | 费用 |
|------|------|
| 普通事务官 | 20 +（等级 - 1）× 1 |
| 传奇（unique）事务官 | 40 +（等级 - 1）× 1 |
| 单次借调上限 | 100 臣道点数 |

费用写在源码顶部（`BA_COST_BASE_NORMAL` / `BA_COST_BASE_LEGENDARY` /
`BA_COST_PER_LEVEL` / `BA_COST_MAX`），没有 MCT 选项。`ba_cost_for()` 里
有 `cost > 100 -> 100` 的上限保护。

## MCT 设置项

| 选项 key | 默认 | 说明 |
|---------|------|------|
| `borrow_debug` | 开（测试阶段） | 输出 `[BorrowAgent]` 调试日志 |

MCT 是可选的；没装 MCT 时默认开启日志。订阅这个 mod 就是为了借调，
所以没有「启用按钮」之类的开关。

## 安装

1. 把 `dist/BorrowAllyAgents.pack` 复制到
   `F:\SteamLibrary\steamapps\common\Total War WARHAMMER III\data\`
2. 启动器里勾选 **BorrowAllyAgents.pack**（本地包不会自动启用）。
3. 进入战役。

## 实现方式（重要）

引擎没有“把角色转派系”的脚本接口（`cm:` 里没有 transfer character）。本 mod 采用引擎自带的角色替换流程：

1. 记录原事务官：类型/子类型、等级、技能（含等级）、特性、装备、名字、长生久视、坐标。
2. 在玩家派系生成同子类型的新事务官（`cm:create_agent`）。
3. 把等级、技能、特性、装备、名字复制过去。
4. 让原事务官永久死亡（先 `suppress_immortality`，再 `kill_character_and_commanded_unit`）。
5. 扣除臣道点数（`cm:war_coordination():set_faction_favour_points_toward_faction`）。

传奇事务官优先走 `cm:spawn_unique_agent_at_character`。

## 测试日志

日志由 MCT 选项 **「输出借调调试日志」**（`borrow_debug`）控制，测试阶段默认开启；
关闭后完全不写日志。所有日志都带 `[BorrowAgent]` 前缀，写在：

`F:\SteamLibrary\steamapps\common\Total War WARHAMMER III\lua_mod_log.txt`

（注意：Lua 的 `out()` 只写游戏控制台，不写这个文件；本 mod 用的是 mod loader
的 `ModLog()`，它才会写文件。）

第一版会额外输出：

- 打开过的面板名（`PanelOpenedCampaign: ...`）
- 选中的角色/军队 cqi（`CharacterSelected: ...`）
- `units_panel` 中每个 `LandUnit N` 的组件名、位置、尺寸、上下文 id、角色 cqi、子类型、派系、等级、是否 unique
- 点击按钮后的费用、臣道点数、生成/复制/删除每一步的结果

## 测试步骤

1. 开局后与任意派系签订军事同盟。
2. 让盟友军队里带一个事务官（最好等级 > 1，并带几件装备）。
3. 选中该盟友军队，确认事务官兵牌上方出现「借调」按钮。
4. 点击按钮，确认：
   - 臣道点数按费用减少；
   - 玩家派系多出同名/同等级/同技能的事务官；
   - 盟友军队里原事务官消失。
5. 把 `lua_mod_log.txt` 发回来（尤其是 `[BorrowAgent]` 开头的行）。

## 已知限制 / 待验证

- 跨种族创建事务官是否被引擎允许（测试日志会显示 `create_agent` 是否成功）。
- `character_details_set_rank` + `cm:add_skill` 是否会留下多余技能点。
- 传奇事务官的唯一性处理有两条路径，日志会说明走了哪条。
- 按钮位置按兵牌实时坐标计算；翻页/滚动后会重新布局（每 1.2 秒兜底刷新一次）。
