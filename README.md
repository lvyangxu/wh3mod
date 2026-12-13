# wh3mod —《全面战争：战锤3》Mod 合集

《全面战争：战锤3》（Total War: WARHAMMER III）的脚本 Mod 及其配套工具，统一收在这一个仓库里。

## 包含的 Mod

| 目录 | Mod | 版本 |
| --- | --- | --- |
| [auto-equip-rare-ancillaries](auto-equip-rare-ancillaries/) | **一键装备蓝色装备**（AutoEquipRareAncillaries）：每个回合开始时，把派系背包里所有空闲的稀有（蓝）装备自动装给已拥有「长生久视」的事务官；同名装备也能分配；也可在 MCT 里开启手动按钮随时点一次 | 1.61.0 |
| [hero-auto-skill](hero-auto-skill/) | **事务官 / 领主自动分配技能点**（AutoSkillPointsForAgents）：事务官被招募、召唤或伤愈回到地图时，自动勾选技能树左上角的「自动分配技能点数」；领主需在 MCT 里单独开启 | 1.4.1 |
| [borrow-ally-agents](borrow-ally-agents/) | **借调盟友事务官**（BorrowAllyAgents）：选中盟友军队后，事务官卡牌上会出现「借调」按钮，花忠诚点数把该事务官转到自己派系，保留单位、坐骑、立绘、技能与装备 | 1.6.0 |

三个 Mod **完全独立**，可以单独启用 / 停用任意一个。

## 其他目录

| 目录 | 说明 |
| --- | --- |
| [collections/agent-squad-toolkit](collections/agent-squad-toolkit/) | 创意工坊合集「事务官大队小工具」的标题、描述与品牌图 |
| [wh3-modding](wh3-modding/) | WH3 Mod 开发手册（`SKILL.md`）与 PFH5 `.pack` 读写脚本 |
| [tools](tools/) | Interception 输入自动化调试脚本（第三方二进制与日志不入库） |

## 单个 Mod 的目录结构

三个 Mod 目录的布局一致：

```text
<mod>/
├── src/        打包进 .pack 的源文件（script/campaign/mod/*.lua、script/mct/settings/*.lua）
├── dist/       构建产物（.pack 与封面图），安装时复制进游戏目录
├── tools/      构建 / 解析辅助脚本，不随 Mod 发布
├── workshop/   创意工坊发布素材（标题、描述、更新日志、封面与截图）
├── README.md   该 Mod 的详细说明
└── LICENSE
```

## 构建

在每个 Mod 目录下运行（Python 3，无第三方依赖）：

```powershell
cd auto-equip-rare-ancillaries
python tools/build_pack.py src dist/AutoEquipRareAncillaries.pack

cd ..\hero-auto-skill
python tools/build_pack.py src dist/AutoSkillPointsForAgents.pack

cd ..\borrow-ally-agents
python tools/build_pack.py src dist/BorrowAllyAgents.pack
```

> 只打包 `src/` 目录的内容；开发辅助脚本留在 `src/` 之外，不会进发布包。脚本 Mod 的 `.lua` 文件名和全局入口函数必须全小写（引擎会把 pack 内路径转成小写）。

## 安装

1. 把 `dist\<Mod>.pack` 复制到游戏安装目录的 `data\` 下；
2. 在启动器的 Mod 列表里勾选它（本地 pack 显示的是文件名）；
3. 进战役。

工坊版本由 Steam 托管：校验文件完整性、取消再订阅、重新下载都会把它还原成旧版本，所以 `dist\` 里的构建产物一直保留在仓库里，随时可以重新覆盖。

## 关于本仓库

原先 `auto-equip-rare-ancillaries` 与 `hero-auto-skill` 是各自独立的仓库，维护两个仓库太麻烦，现已合并到这一个 `wh3mod` 仓库中；旧的独立仓库将删除。合并时从单次提交开始，历史不再延续。

各 Mod 目录内的素材归各自作者所有；游戏本体资源（截图、解包数据、官方文档）不在本仓库内。

## 许可

[MIT](LICENSE) © 2026 chashaobao
