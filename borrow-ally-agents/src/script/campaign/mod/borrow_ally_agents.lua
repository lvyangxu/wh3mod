----------------------------------------------------------------------
-- 借调盟友事务官 / Borrow Allied Agents
--
-- 选中盟友军队时，为军队里的每个事务官兵牌下方显示「借调」按钮。
-- 点击后花费臣道点数，把该事务官转到玩家派系。
--
-- 转移方式：对原角色直接 cm:reassign_character 改阵营，
-- 再用 enter_limbo / leave_limbo 把它从原军队摘出并放到玩家领袖附近。
-- 同一个角色对象换阵营，单位/坐骑/立绘/2D 头像/技能全部保留。
-- 费用不区分普通/传奇；普通事务官走 reassign 路径，传奇事务官保留 unique 分支。
--
-- 文件名必须与入口函数名一致且全小写：
--   script/campaign/mod/borrow_ally_agents.lua -> function borrow_ally_agents()
----------------------------------------------------------------------

local BA_VERSION = "1.6.0";

----------------------------------------------------------------------
-- 配置（最终数值）
----------------------------------------------------------------------
-- 所有事务官统一：20 +（等级 - 1）× 1
-- 单次借调费用上限：100 臣道点数
local BA_COST_BASE_NORMAL = 20;
local BA_COST_PER_LEVEL = 1;
local BA_COST_MAX = 100;

-- 跨文化克隆时，游戏会退回玩家文化的默认模型（比如 Cathay 的白胡子法师）。
-- 这里对已知子类型硬编码原文化的 art set，克隆后用 model override 修 3D 立绘。
-- 只影响 3D 模型/porthole；2D 兵牌头像仍然来自文化数据，需要 DB 表补。
local BA_MODEL_OVERRIDE_BY_SUBTYPE = {
	-- 吸血鬼伯爵 / 吸血鬼海岸常用事务官
	["wh_dlc05_vmp_vampire_shadow"] = "wh_main_art_set_vmp_vampire_01_shadow",
	["wh_main_vmp_vampire_death"] = "wh_main_art_set_vmp_vampire_01",
	["wh_main_vmp_necromancer"] = "wh_main_art_set_vmp_necromancer_01",
	["wh_main_vmp_wight_king"] = "wh_main_art_set_vmp_wight_king_01",
	["wh_main_vmp_banshee"] = "wh_main_art_set_vmp_banshee_01",
	["wh2_dlc11_cst_mourngul"] = "wh2_dlc11_art_set_cst_mourngul_haunter_01",
	-- 莱米亚 / 纳迦什
	["wh3_dlc29_vmp_lahmian_vampire"] = "wh3_dlc29_art_set_vmp_lahmian_vampire_01",
	["wh3_dlc29_vmp_master_necromancer_undeath"] = "wh3_dlc29_art_set_vmp_master_necromancer_01_undeath",
};

----------------------------------------------------------------------
-- MCT（Mod Configuration Tool，可选）
----------------------------------------------------------------------
local BA_MCT_MOD_KEY = "borrow_ally_agents";
local BA_MCT_OPTION_DEBUG = "borrow_debug";

-- MCT 未安装时的默认值（测试版：日志开）
local ba_debug_enabled = false;

local function ba_mct_get(option_key, fallback)
	if get_mct == nil then
		return fallback;
	end;

	local ok, value = pcall(function()
		local mct = get_mct();
		local mod = mct:get_mod_by_key(BA_MCT_MOD_KEY);
		if mod == nil then
			return nil;
		end;

		local option = mod:get_option_by_key(option_key);
		if option == nil then
			return nil;
		end;

		return option:get_selected_setting();
	end);

	if ok and value ~= nil then
		return value;
	end;

	return fallback;
end;

local function ba_refresh_settings()
	ba_debug_enabled = ba_mct_get(BA_MCT_OPTION_DEBUG, false) == true;
end;

----------------------------------------------------------------------
-- 日志（必须用 ModLog 才会写 lua_mod_log.txt；out 只写控制台）
----------------------------------------------------------------------
local BA_LOG_PREFIX = "[BorrowAgent]";

local ba_logged_once = {};

local function ba_log(msg)
	if not ba_debug_enabled then
		return;
	end;

	local text = BA_LOG_PREFIX .. " " .. tostring(msg);
	pcall(function()
		if ModLog ~= nil then
			ModLog(text);
		else
			out(text);
		end;
	end);
end;

local function ba_log_once(key, msg)
	if ba_logged_once[key] then
		return;
	end;
	ba_logged_once[key] = true;
	ba_log(msg);
end;

----------------------------------------------------------------------
-- 小工具
----------------------------------------------------------------------
local function ba_call(fn, label)
	local ok, res = pcall(fn);
	if not ok then
		ba_log("call failed [" .. tostring(label) .. "]: " .. tostring(res));
		return nil;
	end;
	return res;
end;

local function ba_char_cco(cqi)
	local ok, res = pcall(function()
		return cco("CcoCampaignCharacter", tostring(cqi));
	end);
	if ok and res then
		return res;
	end;

	ok, res = pcall(function()
		return cco("CcoCampaignCharacter", cqi);
	end);
	if ok and res then
		return res;
	end;

	return nil;
end;

local function ba_cco_call(cco_obj, expr)
	if not cco_obj then
		return nil;
	end;
	local ok, res = pcall(function()
		return cco_obj:Call(expr);
	end);
	if not ok then
		return nil;
	end;
	return res;
end;

local function ba_player_faction()
	local f = ba_call(function()
		return cm:get_local_faction(true);
	end, "get_local_faction");
	if f and f ~= false and not f:is_null_interface() then
		return f;
	end;
	return nil;
end;

local function ba_get_char(cqi)
	local c = ba_call(function()
		return cm:get_character_by_cqi(cqi);
	end, "get_character_by_cqi");
	if c and c ~= false and not c:is_null_interface() then
		return c;
	end;
	return nil;
end;

local function ba_is_allied(player, other)
	if not player or not other then
		return false;
	end;
	if player:name() == other:name() then
		return false;
	end;

	local ok, res = pcall(function()
		return player:military_allies_with(other);
	end);
	if ok and res then
		return true;
	end;

	ok, res = pcall(function()
		return player:is_ally_vassal_or_client_state_of(other);
	end);
	if ok and res then
		return true;
	end;

	ok, res = pcall(function()
		return other:is_vassal_of(player);
	end);
	if ok and res then
		return true;
	end;

	return false;
end;

local function ba_cost_for(rank, unique)
	-- 不再区分普通/传奇：所有事务官统一按普通算法 20 +（等级-1）
	local base = BA_COST_BASE_NORMAL;

	local lvl = tonumber(rank) or 1;
	if lvl < 1 then
		lvl = 1;
	end;

	local cost = base + (lvl - 1) * BA_COST_PER_LEVEL;

	-- 上限保护：任何情况下单次借调不超过 100
	if cost > BA_COST_MAX then
		cost = BA_COST_MAX;
	end;
	if cost < 0 then
		cost = 0;
	end;

	return cost;
end;

local function ba_war_coordination()
	local ok, wc = pcall(function()
		return cm:war_coordination();
	end);
	if ok then
		return wc;
	end;
	return nil;
end;

local function ba_get_allegiance(player, ally)
	local wc = ba_war_coordination();
	if not wc then
		return nil;
	end;
	local ok, res = pcall(function()
		return wc:get_faction_favour_points_toward_faction(player, ally);
	end);
	if ok then
		return tonumber(res) or res;
	end;
	return nil;
end;

local function ba_later(delay, fn)
	local ok = pcall(function()
		cm:real_callback(fn, delay);
	end);
	if not ok then
		pcall(function()
			cm:callback(fn, delay);
		end);
	end;
end;

local function ba_cqi_of(char)
	local cqi = nil;
	pcall(function()
		cqi = char:command_queue_index();
	end);
	return cqi;
end;

----------------------------------------------------------------------
-- 刷新调度
----------------------------------------------------------------------
local ba_refresh;
local ba_refresh_queued = {};

local function ba_schedule_refresh(delay)
	local key = tostring(delay);
	if ba_refresh_queued[key] then
		return;
	end;
	ba_refresh_queued[key] = true;
	ba_later(delay, function()
		ba_refresh_queued[key] = nil;
		ba_refresh();
	end);
end;

----------------------------------------------------------------------
-- UI
----------------------------------------------------------------------
local BA_BUTTON_PREFIX = "ba_borrow_agent_";
-- 原版「借调军队」用的就是 round_extra_small_button + icon_loan_army.png
local BA_BUTTON_TEMPLATE = "ui/templates/round_extra_small_button";
local BA_BUTTON_ICON = "ui/skins/warhammer3/icon_loan_army.png";
local BA_BUTTON_COMPONENT_ID = "round_extra_small_button";
local BA_BUTTON_SIZE = 24;
local BA_BUTTON_GAP = 2;

local ba_active_buttons = {};

local function ba_destroy_all_buttons()
	for name, rec in pairs(ba_active_buttons) do
		if is_uicomponent(rec.component) then
			pcall(function()
				rec.component:RemoveTopMost();
			end);
			pcall(function()
				rec.component:Destroy();
			end);
		end;
		ba_active_buttons[name] = nil;
	end;
end;

local function ba_find_panel()
	return find_uicomponent(core:get_ui_root(), "units_panel", "main_units_panel");
end;

local function ba_panel_visible()
	local root = find_uicomponent(core:get_ui_root(), "units_panel");
	if not is_uicomponent(root) then
		return false;
	end;
	local ok, visible = pcall(function()
		return root:VisibleFromRoot();
	end);
	if ok then
		return visible == true;
	end;
	return true;
end;

-- 从一个组件上读角色 cqi：先 CcoCampaignUnit -> CharacterContext，
-- 再直接读 CcoCampaignCharacter（英雄卡可能只有后者）。
local function ba_character_cqi_from_component(comp)
	local ok, unit_cco = pcall(function()
		return comp:GetContextObject("CcoCampaignUnit");
	end);
	if ok and unit_cco and ba_cco_call(unit_cco, "IsCharacter") then
		local char_cco = ba_cco_call(unit_cco, "CharacterContext");
		if char_cco then
			local cqi = ba_cco_call(char_cco, "CQI");
			if type(cqi) ~= "number" then
				cqi = tonumber(cqi);
			end;
			if cqi then
				return cqi;
			end;
		end;
	end;

	local ok2, char_cco2 = pcall(function()
		return comp:GetContextObject("CcoCampaignCharacter");
	end);
	if ok2 and char_cco2 then
		local cqi = ba_cco_call(char_cco2, "CQI");
		if type(cqi) ~= "number" then
			cqi = tonumber(cqi);
		end;
		if cqi then
			return cqi;
		end;
	end;

	return nil;
end;

local function ba_child_character(card)
	-- 根节点带 CcoCampaignUnit：普通兵牌直接判定，不再向下找
	local ok, unit_cco = pcall(function()
		return card:GetContextObject("CcoCampaignUnit");
	end);
	if ok and unit_cco then
		if not ba_cco_call(unit_cco, "IsCharacter") then
			return nil;
		end;

		local char_cco = ba_cco_call(unit_cco, "CharacterContext");
		if char_cco then
			local cqi = ba_cco_call(char_cco, "CQI");
			if type(cqi) ~= "number" then
				cqi = tonumber(cqi);
			end;
			if cqi then
				return cqi;
			end;
		end;

		return nil;
	end;

	-- 根节点没有 CcoCampaignUnit：先试 CcoCampaignCharacter
	local cqi = ba_character_cqi_from_component(card);
	if cqi then
		return cqi;
	end;

	-- 英雄卡可能是复合组件，上下文挂在子组件上：
	-- 从卡片根节点向下 BFS，最多看 80 个组件，找第一个带角色上下文的。
	local queue = { card };
	local index = 1;
	local visited = 0;

	while index <= #queue and visited < 80 do
		local comp = queue[index];
		index = index + 1;
		visited = visited + 1;

		local n = 0;
		pcall(function()
			n = comp:ChildCount();
		end);
		if n > 40 then
			n = 40;
		end;

		for i = 0, n - 1 do
			local child = nil;
			pcall(function()
				child = UIComponent(comp:Find(i, false));
			end);
			if is_uicomponent(child) then
				local child_cqi = ba_character_cqi_from_component(child);
				if child_cqi then
					return child_cqi;
				end;
				queue[#queue + 1] = child;
			end;
		end;
	end;

	return nil;
end;

local function ba_ensure_button(panel, name)
	-- 已经创建过：直接复用（模板实例的 root 会被销毁，不能再靠 find_uicomponent 找）
	local rec = ba_active_buttons[name];
	if rec and is_uicomponent(rec.component) then
		return rec.component;
	end;

	local ok, created = pcall(function()
		return panel:CreateComponent(name, BA_BUTTON_TEMPLATE);
	end);
	if not ok or not created then
		ba_log_once("create_" .. name,
			"CreateComponent failed for " .. tostring(name) .. ": " .. tostring(created));
		return nil;
	end;

	local root = UIComponent(created);
	if not is_uicomponent(root) then
		ba_log_once("wrap_" .. name, "UIComponent() wrap failed for " .. tostring(name));
		return nil;
	end;

	local root_id = nil;
	pcall(function()
		root_id = root:Id();
	end);

	local button = nil;
	if root_id == BA_BUTTON_COMPONENT_ID then
		button = root;
	else
		button = find_uicomponent(root, BA_BUTTON_COMPONENT_ID);
		if is_uicomponent(button) then
			-- 把按钮从模板 root 挪到面板下，避免 root 盖住整个屏幕
			local adopted = pcall(function()
				panel:Adopt(button:Address());
			end);
			ba_log_once("adopt_" .. name, "icon button adopt=" .. tostring(adopted));
			if adopted then
				pcall(function()
					root:Destroy();
				end);
			end;
		end;
	end;

	if not is_uicomponent(button) then
		-- 有些模板把组件本身作为根返回，这时 root 就是按钮
		local child_count = 0;
		pcall(function()
			child_count = root:ChildCount();
		end);
		if child_count == 0 then
			button = root;
		end;
	end;

	if not is_uicomponent(button) then
		ba_log_once("template_" .. name,
			"could not find " .. BA_BUTTON_COMPONENT_ID .. " in created layout (root id="
			.. tostring(root_id) .. ")");
		return nil;
	end;

	pcall(function()
		button:SetImagePath(BA_BUTTON_ICON, 0);
	end);

	pcall(function()
		button:SetCanResizeWidth(true);
		button:SetCanResizeHeight(true);
	end);

	return button;
end;

local function ba_configure_button(button, card, tooltip, panel)
	-- 不 reparent：把卡牌相对各级父容器的坐标累加到 panel 坐标系，
	-- 这样英雄卡（AgentUnit）和普通兵牌都能放对位置，也不会扰动布局。
	local x, y = 0, 0;
	local card_w = BA_BUTTON_SIZE;
	local card_h = BA_BUTTON_SIZE;
	pcall(function()
		local w, h = card:Dimensions();
		card_w = w or card_w;
		card_h = h or card_h;
	end);

	local node = card;
	local depth = 0;
	while is_uicomponent(node) and node ~= panel and depth < 10 do
		local nx, ny = 0, 0;
		pcall(function()
			nx, ny = node:Position();
		end);
		x = x + nx;
		y = y + ny;

		local p = nil;
		pcall(function()
			p = node:Parent();
		end);
		if not is_uicomponent(p) then
			break;
		end;
		node = p;
		depth = depth + 1;
	end

	if type(card_w) ~= "number" or card_w < BA_BUTTON_SIZE then
		card_w = BA_BUTTON_SIZE;
	end;
	if type(card_h) ~= "number" or card_h < BA_BUTTON_SIZE then
		card_h = BA_BUTTON_SIZE;
	end;

	-- 放在卡牌下方，留 2px 间隔（不再压进卡牌）；
	-- 配合 RegisterTopMost 保证整颗按钮可点。
	if type(card_h) ~= "number" or card_h < 40 then
		card_h = 60;
	end;
	local bx = x + (card_w - BA_BUTTON_SIZE) / 2;
	local by = y + card_h + BA_BUTTON_GAP;

	pcall(function()
		button:Resize(BA_BUTTON_SIZE, BA_BUTTON_SIZE);
		button:MoveTo(bx, by);
		button:SetVisible(true);
	end);

	-- 关键：注册为 topmost，脱离普通层级，画在所有 UI 之上，
	-- 否则卡牌下方那部分会被面板/底部条挡住输入，只有重叠处能点。
	pcall(function()
		button:RegisterTopMost();
	end);

	pcall(function()
		button:SetTooltipText(tooltip, true);
	end);
end;

local function ba_handle_card(panel, card, index, player, seen)
	local cqi = ba_child_character(card);
	if not cqi then
		return;
	end;

	local char = ba_get_char(cqi);
	if not char then
		return;
	end;

	local is_agent = ba_call(function()
		return cm:char_is_agent(char);
	end, "char_is_agent");
	if not is_agent then
		return;
	end;

	local faction = char:faction();
	local name = BA_BUTTON_PREFIX .. tostring(cqi);

	-- 角色一旦属于玩家（或不再是可借调目标），销毁残留按钮
	if not faction or faction:name() == player:name() then
		local rec = ba_active_buttons[name];
		if rec and is_uicomponent(rec.component) then
			pcall(function()
				rec.component:RemoveTopMost();
			end);
			pcall(function()
				rec.component:Destroy();
			end);
		end;
		ba_active_buttons[name] = nil;
		return;
	end;

	-- 诊断：如果这个事务官正被租借给玩家，记录它的阵营/租借状态
	local loaned = false;
	pcall(function()
		loaned = char:is_loaned();
	end);
	if loaned then
		ba_log_once("loaned_" .. tostring(cqi),
			"LOANED character cqi=" .. tostring(cqi)
			.. " faction=" .. tostring(faction:name())
			.. " player=" .. tostring(player:name())
			.. " wounded=" .. tostring(char:is_wounded()));
	end;

	if char:is_wounded() or not char:is_alive() then
		return;
	end;

	if not ba_is_allied(player, faction) then
		ba_log_once("not_allied_" .. tostring(cqi),
			"agent " .. tostring(cqi) .. " (" .. tostring(char:character_subtype_key())
			.. ") skipped: " .. faction:name() .. " is not an ally of " .. player:name());
		return;
	end;

	local details = ba_call(function()
		return char:character_details();
	end, "character_details");

	local unique = false;
	if details then
		unique = ba_call(function()
			return details:is_unique();
		end, "is_unique") == true;
	end;

	local rank = char:rank();
	local cost = ba_cost_for(rank, unique);
	local current = ba_get_allegiance(player, faction);

	local button = ba_ensure_button(panel, name);
	if not button then
		return;
	end;

	local current_text = "?";
	if type(current) == "number" then
		current_text = string.format("%.0f", current);
	end;

	local tooltip = string.format(
		"借调该事务官到你的派系\n花费 %d 臣道点数（当前 %s）\n等级 %d",
		cost, current_text, tonumber(rank) or 1
	);

	if type(current) == "number" and current < cost then
		tooltip = tooltip .. "\n（臣道点数不足）";
	end;

	ba_configure_button(button, card, tooltip, panel);

	seen[name] = true;
	ba_active_buttons[name] = {
		component = button,
		cqi = cqi,
		cost = cost,
		unique = unique,
		rank = rank,
	};

	ba_log_once("button_" .. tostring(cqi) .. "_" .. tostring(rank) .. "_" .. tostring(unique),
		string.format("button for agent %s (%s) rank=%s unique=%s cost=%d at LandUnit %d",
			tostring(cqi), tostring(char:character_subtype_key()), tostring(rank),
			tostring(unique), cost, index));
end;

ba_refresh = function()
	if not core or not cm then
		return;
	end;

	local panel = ba_find_panel();
	if not is_uicomponent(panel) or not ba_panel_visible() then
		ba_destroy_all_buttons();
		return;
	end;

	local units = find_uicomponent(panel, "units");
	if not is_uicomponent(units) then
		ba_destroy_all_buttons();
		return;
	end;

	local player = ba_player_faction();
	if not player then
		return;
	end;

	local seen = {};
	local count = 0;
	pcall(function()
		count = units:ChildCount();
	end);

	-- 不依赖 "LandUnit N" 命名：遍历 units 的所有 child，
	-- 英雄卡可能是另一种名字，或者直接带 CcoCampaignCharacter 上下文。
	for i = 0, count - 1 do
		local card = nil;
		pcall(function()
			card = UIComponent(units:Find(i, false));
		end);
		if is_uicomponent(card) then
			ba_handle_card(panel, card, i, player, seen);
		end;
	end;

	for name, rec in pairs(ba_active_buttons) do
		if not seen[name] then
			if is_uicomponent(rec.component) then
				pcall(function()
					rec.component:Destroy();
				end);
			end;
			ba_active_buttons[name] = nil;
		end;
	end;
end;

----------------------------------------------------------------------
-- 快照
----------------------------------------------------------------------
local function ba_snapshot(char)
	local snap = {};

	local ok = pcall(function()
		snap.cqi = char:command_queue_index();
		snap.fm_cqi = char:family_member():command_queue_index();
		snap.type = char:character_type_key();
		snap.subtype = char:character_subtype_key();
		snap.rank = char:rank();
		snap.forename = char:get_forename();
		snap.surname = char:get_surname();
		snap.x = char:logical_position_x();
		snap.y = char:logical_position_y();
	end);

	if not ok then
		ba_log("snapshot: base data failed");
		return nil;
	end;

	local details = ba_call(function()
		return char:character_details();
	end, "character_details(snapshot)");

	snap.unique = false;
	snap.immortal = false;
	snap.traits = {};

	if details then
		snap.unique = ba_call(function()
			return details:is_unique();
		end, "is_unique(snapshot)") == true;
		snap.immortal = ba_call(function()
			return details:is_immortal();
		end, "is_immortal(snapshot)") == true;

		local traits = ba_call(function()
			return details:all_traits();
		end, "all_traits(snapshot)");
		if type(traits) == "table" then
			snap.traits = traits;
		end;
	end;

	snap.skills = {};
	snap.ancillaries = {};

	local char_cco = ba_char_cco(snap.cqi);
	if char_cco then
		local n = tonumber(ba_cco_call(char_cco, "SkillList.Size")) or 0;
		for i = 0, n - 1 do
			local key = ba_cco_call(char_cco, "SkillList.At(" .. tostring(i) .. ").Key");
			local level = tonumber(ba_cco_call(char_cco, "SkillList.At(" .. tostring(i) .. ").Level")) or 0;
			local is_bg = ba_cco_call(char_cco, "SkillList.At(" .. tostring(i) .. ").IsBackgroundSkill");
			if key and level > 0 and not is_bg then
				table.insert(snap.skills, { key = key, level = level });
			end;
		end;

		local m = tonumber(ba_cco_call(char_cco, "AncillaryList.Size")) or 0;
		for i = 0, m - 1 do
			local key = ba_cco_call(char_cco,
				"AncillaryList.At(" .. tostring(i) .. ").AncillaryRecordContext.Key");
			if key then
				table.insert(snap.ancillaries, key);
			end;
		end;
	else
		ba_log("snapshot: could not build CcoCampaignCharacter for cqi " .. tostring(snap.cqi));
	end;

	-- 原角色的单位记录（坐骑槽/坐骑选项就是按这个单位来的）
	snap.unit_key = nil;
	if char_cco then
		local unit_ctx = ba_cco_call(char_cco, "UnitContext");
		if unit_ctx then
			local unit_rec = ba_cco_call(unit_ctx, "UnitRecordContext");
			if unit_rec then
				snap.unit_key = ba_cco_call(unit_rec, "Key");
			end;
		end;
	end;

	ba_log(string.format(
		"snapshot: subtype=%s type=%s rank=%s unique=%s immortal=%s unit=%s traits=%d skills=%d ancillaries=%d pos=%s,%s",
		tostring(snap.subtype), tostring(snap.type), tostring(snap.rank), tostring(snap.unique),
		tostring(snap.immortal), tostring(snap.unit_key), #snap.traits, #snap.skills, #snap.ancillaries,
		tostring(snap.x), tostring(snap.y)
	));

	return snap;
end;

----------------------------------------------------------------------
-- 生成
----------------------------------------------------------------------
local ba_player_character_ids;
local ba_find_new_character;

local function ba_spawn_clone(player, snap)
	-- 原角色在盟友军队里，原坐标是占用的，create_agent 会返回 null。
	-- 先让寻路给一个附近的合法落点（原版升级脚本也是这么做的）。
	local x, y = snap.x, snap.y;
	local ok_pos, nx, ny = pcall(function()
		return cm:find_valid_spawn_location_for_character_from_position(player:name(), snap.x, snap.y, false);
	end);
	if ok_pos and nx and ny and nx ~= -1 and ny ~= -1 then
		x, y = nx, ny;
	end;

	ba_log(string.format("spawn position: %s,%s (original %s,%s)",
		tostring(x), tostring(y), tostring(snap.x), tostring(snap.y)));

	local cap = ba_call(function()
		return player:agent_cap(snap.type);
	end, "agent_cap");
	local remaining = ba_call(function()
		return player:agent_cap_remaining(snap.type);
	end, "agent_cap_remaining");
	ba_log("agent type=" .. tostring(snap.type) .. " cap=" .. tostring(cap)
		.. " remaining=" .. tostring(remaining));

	-- 如果该类型事务官容量已满，临时 +1 容量再生成
	local cap_bumped = false;
	if type(remaining) == "number" and remaining <= 0 then
		local p = ba_call(function()
			return cm:create_payload();
		end, "create_payload(cap)");
		if p then
			local ok_add = pcall(function()
				p:agent_capacity_adjustment(player, snap.type, 1);
			end);
			if ok_add then
				local ok_apply = pcall(function()
					cm:apply_payload(p, player);
				end);
				cap_bumped = ok_apply;
				ba_log("agent cap +1 applied=" .. tostring(ok_apply));
			end;
		end;
	end;

	local ok, res = pcall(function()
		return cm:create_agent(player:name(), snap.type, snap.subtype, x, y);
	end);

	-- 恢复临时容量（新事务官已经占住自己的槽位）
	if cap_bumped then
		local p2 = ba_call(function()
			return cm:create_payload();
		end, "create_payload(cap undo)");
		if p2 then
			pcall(function()
				p2:agent_capacity_adjustment(player, snap.type, -1);
			end);
			pcall(function()
				cm:apply_payload(p2, player);
			end);
			ba_log("agent cap -1 restored");
		end;
	end;

	if ok and res and res ~= false and not res:is_null_interface() then
		ba_log("create_agent ok: cqi=" .. tostring(ba_cqi_of(res)) .. " faction="
			.. tostring(ba_call(function() return res:faction():name(); end, "new faction")));
		return res;
	end;

	if ok then
		ba_log("create_agent returned null for subtype " .. tostring(snap.subtype));
	else
		ba_log("create_agent error: " .. tostring(res));
	end;

	-- 备用：spawn_agent_at_position（没有返回值，用前后角色列表差集找）
	local before = ba_player_character_ids(player);
	local ok2, err2 = pcall(function()
		cm:spawn_agent_at_position(player, x, y, snap.type, snap.subtype);
	end);
	ba_log("spawn_agent_at_position ok=" .. tostring(ok2)
		.. (ok2 and "" or (" err=" .. tostring(err2))));

	local found = ba_find_new_character(player, snap.subtype, before);
	if found then
		ba_log("spawn_agent_at_position found new character: cqi=" .. tostring(ba_cqi_of(found)));
		return found;
	end;

	ba_log("spawn_agent_at_position did not produce a character");
	return nil;
end;

ba_player_character_ids = function(player)
	local set = {};
	local list = ba_call(function()
		return player:character_list();
	end, "character_list");
	if not list then
		return set;
	end;

	local n = 0;
	pcall(function()
		n = list:num_items();
	end);

	for i = 0, n - 1 do
		local c = nil;
		pcall(function()
			c = list:item_at(i);
		end);
		if c and not c:is_null_interface() then
			local cqi = ba_cqi_of(c);
			if cqi then
				set[cqi] = true;
			end;
		end;
	end;

	return set;
end;

ba_find_new_character = function(player, subtype, before)
	local list = ba_call(function()
		return player:character_list();
	end, "character_list(find)");
	if not list then
		return nil;
	end;

	local n = 0;
	pcall(function()
		n = list:num_items();
	end);

	for i = 0, n - 1 do
		local c = nil;
		pcall(function()
			c = list:item_at(i);
		end);
		if c and not c:is_null_interface() then
			local cqi = ba_cqi_of(c);
			if cqi and not before[cqi] then
				local st = nil;
				pcall(function()
					st = c:character_subtype_key();
				end);
				if st == subtype then
					return c;
				end;
			end;
		end;
	end;

	return nil;
end;

local function ba_spawn_unique(player, snap, old_cqi, before, on_done)
	local ok, err = pcall(function()
		cm:spawn_unique_agent_at_character(player:command_queue_index(), snap.subtype, old_cqi, true);
	end);
	ba_log("spawn_unique_agent_at_character(" .. tostring(snap.subtype) .. ") ok=" .. tostring(ok)
		.. (ok and "" or (" err=" .. tostring(err))));

	ba_later(0.5, function()
		local found = ba_find_new_character(player, snap.subtype, before);
		if found then
			ba_log("unique agent found: cqi=" .. tostring(ba_cqi_of(found)));
		else
			ba_log("unique agent NOT found after spawn");
		end;
		on_done(found);
	end);
end;

----------------------------------------------------------------------
-- 复制 / 删除 / 扣费
----------------------------------------------------------------------
local function ba_ancillary_keys(char)
	local keys = {};
	local cco_obj = ba_char_cco(char:command_queue_index());
	if not cco_obj then
		return keys;
	end;

	local n = tonumber(ba_cco_call(cco_obj, "AncillaryList.Size")) or 0;
	for i = 0, n - 1 do
		local key = ba_cco_call(cco_obj,
			"AncillaryList.At(" .. tostring(i) .. ").AncillaryRecordContext.Key");
		if key then
			keys[key] = true;
		end;
	end;

	return keys;
end;

local function ba_copy_character(old_char, snap, new_char)
	local lookup = nil;
	pcall(function()
		lookup = cm:char_lookup_str(new_char);
	end);
	if not lookup then
		lookup = "family_member_cqi:" .. tostring(new_char:family_member():command_queue_index());
	end;

	local new_details = ba_call(function()
		return new_char:character_details();
	end, "character_details(new)");

	-- 等级：add_agent_experience(lookup, rank, true) 实测没有升级（新角色仍是 1 级），
	-- 改用 character_details_set_rank（0 基，传 rank-1），并且不逐个 add_skill，
	-- 这样既保留等级，又不破坏原生技能树。
	local rank_ok = false;
	if new_details then
		rank_ok = pcall(function()
			cm:character_details_set_rank(new_details, math.max(0, (tonumber(snap.rank) or 1) - 1), false);
		end);
	end

	local skills_added = 0;  -- 不再复制已学技能，保留原生技能树

	local traits_added = 0;
	if new_details then
		for _, trait in ipairs(snap.traits) do
			local ok = pcall(function()
				cm:force_add_trait_to_character_details(new_details, trait);
			end);
			if ok then
				traits_added = traits_added + 1;
			end;
		end;
	end;

	local points = nil;
	local skill_list_size = nil;
	local new_rank = nil;
	local new_unit_key = nil;
	local new_cco = ba_char_cco(ba_cqi_of(new_char));
	if new_cco then
		points = ba_cco_call(new_cco, "SkillPointsAvailable");
		skill_list_size = ba_cco_call(new_cco, "SkillList.Size");

		local unit_ctx = ba_cco_call(new_cco, "UnitContext");
		if unit_ctx then
			local unit_rec = ba_cco_call(unit_ctx, "UnitRecordContext");
			if unit_rec then
				new_unit_key = ba_cco_call(unit_rec, "Key");
			end;
		end;
	end;
	pcall(function()
		new_rank = new_char:rank();
	end);
	ba_log("new character: rank=" .. tostring(new_rank)
		.. " skillPoints=" .. tostring(points)
		.. " skillListSize=" .. tostring(skill_list_size)
		.. " unit=" .. tostring(new_unit_key)
		.. " (original unit=" .. tostring(snap.unit_key) .. ")"
		.. " rank_added=" .. tostring(rank_ok));

	-- 修跨文化克隆的 3D 立绘（只对已配置的子类型生效）
	local art_set = BA_MODEL_OVERRIDE_BY_SUBTYPE[snap.subtype];
	if art_set then
		local ok = pcall(function()
			cm:add_character_model_override(new_char, art_set);
		end);
		ba_log("model override: " .. tostring(art_set) .. " ok=" .. tostring(ok));
	end;

	if (snap.forename and snap.forename ~= "") or (snap.surname and snap.surname ~= "") then
		pcall(function()
			cm:change_character_localised_name(new_char, snap.forename or "", snap.surname or "",
				"names_name_2147358938", "names_name_2147358938");
		end);
	end;

	if snap.immortal then
		pcall(function()
			cm:set_character_immortality(lookup, true);
		end);
	end;

	if snap.unique then
		pcall(function()
			cm:set_character_unique(lookup, true);
		end);
	end;

	local moved = false;
	if old_char then
		moved = pcall(function()
			cm:reassign_ancillaries_to_character_of_same_faction(old_char, new_char);
		end);
	end;

	local have = ba_ancillary_keys(new_char);
	local added = 0;
	for _, key in ipairs(snap.ancillaries) do
		if not have[key] then
			local ok = pcall(function()
				cm:force_add_ancillary(new_char, key, false, true);
			end);
			if ok then
				added = added + 1;
			end;
		end;
	end;

	ba_log(string.format(
		"copy: skills_copied=%d (native tree, snapshot had %d) traits=%d/%d ancillaries(reassign=%s, added=%d, total=%d)",
		skills_added, #snap.skills, traits_added, #snap.traits,
		tostring(moved), added, #snap.ancillaries
	));
end;

local function ba_kill_original(char, snap)
	-- 先压制长生久视，再延迟一个短 tick 执行死亡，避免原角色进负伤池后复活
	local suppress_ok = pcall(function()
		cm:suppress_immortality(snap.fm_cqi, true);
	end);

	local lookup = "family_member_cqi:" .. tostring(snap.fm_cqi);
	cm:callback(function()
		local kill_ok = pcall(function()
			cm:kill_character_and_commanded_unit(lookup, false, true);
		end);
		ba_log("remove original: suppress_immortality=" .. tostring(suppress_ok)
			.. " kill=" .. tostring(kill_ok));
	end, 0.2);
end;

local function ba_charge(player, ally, cost, current)
	-- 实测结论：
	--   set_faction_favour_points_toward_faction(player, ally, 值) 会把池子改多；
	--   FactionInteractionContext.DevAddFavourPoints 是空操作；
	--   只有 payload 的 favour_points(ally, -cost) 能正确扣 UI 上的臣道点数。
	local before = ba_get_allegiance(player, ally);

	local payload = ba_call(function()
		return cm:create_payload();
	end, "create_payload(charge)");

	if not payload then
		ba_log("WARNING: could not create payload, allegiance not deducted");
		return;
	end;

	local added = pcall(function()
		payload:favour_points(ally, -cost);
	end);

	local applied = false;
	if added then
		applied = pcall(function()
			cm:apply_payload(payload, player);
		end);
	end;

	local after = ba_get_allegiance(player, ally);

	ba_log(string.format(
		"allegiance charge: add=%s apply=%s cost=%d; wc p->a %s -> %s",
		tostring(added), tostring(applied), cost, tostring(before), tostring(after)
	));

	if not (applied and tonumber(after) and tonumber(before) and tonumber(after) < tonumber(before)) then
		ba_log("WARNING: allegiance was not reduced");
	end;
end;

local function ba_finish_borrow(player, ally, snap, old_char, new_char, cost, current, killed_first)
	ba_copy_character(killed_first and nil or old_char, snap, new_char);

	if not killed_first and old_char then
		ba_kill_original(old_char, snap);
	end;

	ba_charge(player, ally, cost, current);

	local new_rank = nil;
	local new_unique = nil;
	local new_subtype = nil;
	pcall(function()
		new_rank = new_char:rank();
		new_subtype = new_char:character_subtype_key();
		new_unique = new_char:character_details():is_unique();
	end);

	ba_log(string.format(
		"SUCCESS: %s rank=%s -> faction %s; new cqi=%s subtype=%s rank=%s unique=%s; cost=%d",
		tostring(snap.subtype), tostring(snap.rank), player:name(), tostring(ba_cqi_of(new_char)),
		tostring(new_subtype), tostring(new_rank), tostring(new_unique), cost
	));

	ba_schedule_refresh(0.2);
	ba_schedule_refresh(0.6);
end;

----------------------------------------------------------------------
-- 先 reassign（保持存活）→ enter_limbo（从原军队摘出）→ leave_limbo（放地图）
----------------------------------------------------------------------
local ba_spawn_counter = 0;

local function ba_reassign_detach_transfer(player, ally, char, snap, cost, current)
	local cqi = snap.cqi;
	local lookup = nil;
	pcall(function()
		lookup = cm:char_lookup_str(char);
	end);
	if not lookup then
		ba_log("transfer: no lookup string");
		return false;
	end;

	-- 1) 先改阵营（角色保持存活）
	local reassign_ok = false;
	pcall(function()
		cm:reassign_character(cqi, player:command_queue_index());
		reassign_ok = true;
	end);
	ba_log("transfer: reassign ok=" .. tostring(reassign_ok)
		.. " cqi=" .. tostring(cqi)
		.. " target=" .. player:name());

	ba_later(0.3, function()
		local c = nil;
		pcall(function()
			c = cm:get_character_by_cqi(cqi);
		end);
		if not c then
			ba_log("transfer aborted: character gone after reassign");
			return;
		end;

		local faction_name = nil;
		pcall(function()
			faction_name = c:faction():name();
		end);
		ba_log("transfer: after reassign faction=" .. tostring(faction_name));
		if faction_name ~= player:name() then
			ba_log("transfer aborted: faction is not the player");
			return;
		end;

		-- 2) 进 limbo，把角色从原军队里摘出来（现在它是玩家角色）
		local enter_ok = pcall(function()
			cm:enter_limbo(lookup);
		end);
		ba_log("transfer: enter_limbo ok=" .. tostring(enter_ok));

		ba_later(0.3, function()
			local c2 = nil;
			pcall(function()
				c2 = cm:get_character_by_cqi(cqi);
			end);
			if not c2 then
				ba_log("transfer aborted: character gone after enter_limbo");
				return;
			end;

			local w, force = nil, nil;
			pcall(function()
				w = c2:is_wounded();
				local mf = c2:military_force();
				force = (mf ~= nil and not mf:is_null_interface());
			end);
			ba_log("transfer: after limbo wounded=" .. tostring(w)
				.. " has_force=" .. tostring(force));

			-- 3) 落点：领袖旁边（每次换距离）→ 首都 → 原位置
			ba_spawn_counter = ba_spawn_counter + 1;
			local preferred = 2 + (ba_spawn_counter % 6);

			local x, y = -1, -1;
			pcall(function()
				local leader = player:faction_leader();
				if leader then
					-- 正确签名：faction_key, character_lookup, in_same_region, [preferred_distance]
					x, y = cm:find_valid_spawn_location_for_character_from_character(
						player:name(), cm:char_lookup_str(leader), false, preferred);
				end;
			end);

			if not x or x < 0 then
				local region_key = nil;
				pcall(function()
					local home = player:home_region();
					if home and not home:is_null_interface() then
						region_key = home:name();
					end;
				end);

				if region_key then
					pcall(function()
						x, y = cm:find_valid_spawn_location_for_character_from_settlement(
							player:name(), region_key, false, true, preferred);
					end);
				end;
			end;

			if not x or x < 0 then
				x, y = snap.x, snap.y;
			end;

			local leave_ok = pcall(function()
				cm:leave_limbo(lookup, x, y, true);
			end);
			ba_log("transfer: leave_limbo ok=" .. tostring(leave_ok)
				.. " at " .. tostring(x) .. "," .. tostring(y));

			pcall(function()
				cm:replenish_action_points(lookup);
			end);

			-- leave_limbo 有时不真正改位置：0.5 秒后检查，没动就强制 teleport
			ba_later(0.5, function()
				local cc = nil;
				pcall(function()
					cc = cm:get_character_by_cqi(cqi);
				end);
				if not cc then
					return;
				end;

				local cx, cy = nil, nil;
				pcall(function()
					cx = cc:logical_position_x();
					cy = cc:logical_position_y();
				end);

				if cx and cy and (math.abs(cx - x) > 1 or math.abs(cy - y) > 1) then
					local tp_ok = pcall(function()
						cm:teleport_to(lookup, x, y);
					end);
					ba_log("transfer: leave_limbo did not move (pos="
						.. tostring(cx) .. "," .. tostring(cy)
						.. "), teleport_to ok=" .. tostring(tp_ok));
					pcall(function()
						cm:replenish_action_points(lookup);
					end);
				end;
			end);

			-- 4) 扣费
			ba_charge(player, ally, cost, current);

			ba_log("TRANSFER SUCCESS: " .. tostring(snap.subtype)
				.. " cqi=" .. tostring(cqi)
				.. " -> " .. player:name()
				.. " at " .. tostring(x) .. "," .. tostring(y)
				.. " cost=" .. tostring(cost));

			ba_schedule_refresh(0.2);
			ba_schedule_refresh(0.6);

			-- 5) 2 秒后确认
			ba_later(2, function()
				local c3 = nil;
				pcall(function()
					c3 = cm:get_character_by_cqi(cqi);
				end);
				if not c3 then
					ba_log("transfer check: cqi " .. tostring(cqi) .. " no longer exists");
					return;
				end;

				local f, w3, alive, region, region_name, px, py, has_force = nil, nil, nil, nil, nil, nil, nil, nil;
				pcall(function()
					f = c3:faction():name();
					w3 = c3:is_wounded();
					alive = c3:is_alive();
					region = c3:has_region();
					px = c3:logical_position_x();
					py = c3:logical_position_y();
					if region then
						region_name = c3:region():name();
					end;
					local mf = c3:military_force();
					has_force = (mf ~= nil and not mf:is_null_interface());
				end);

				ba_log("transfer check: cqi=" .. tostring(cqi)
					.. " faction=" .. tostring(f)
					.. " wounded=" .. tostring(w3)
					.. " alive=" .. tostring(alive)
					.. " has_region=" .. tostring(region)
					.. " has_force=" .. tostring(has_force)
					.. " pos=" .. tostring(px) .. "," .. tostring(py)
					.. " region=" .. tostring(region_name));
			end);
		end);
	end);

	return true;
end;

----------------------------------------------------------------------
-- 借调
----------------------------------------------------------------------
local ba_last_borrow_by_cqi = {};

local function ba_now()
	local t = 0;
	pcall(function()
		t = os.time();
	end);
	return t;
end;

local function ba_borrow_agent(cqi)
	local now = ba_now();
	-- 只对同一个角色做 1 秒防连点；不同事务官可以连续借
	local last = ba_last_borrow_by_cqi[cqi];
	if now > 0 and last and (now - last) < 1 then
		ba_log("borrow ignored (same agent double click)");
		return;
	end;
	ba_last_borrow_by_cqi[cqi] = now;

	ba_log("borrow requested: cqi=" .. tostring(cqi));

	local char = ba_get_char(cqi);
	if not char then
		ba_log("borrow aborted: character not found");
		return;
	end;

	local player = ba_player_faction();
	if not player then
		ba_log("borrow aborted: no local faction");
		return;
	end;

	local ally = char:faction();
	if not ally then
		ba_log("borrow aborted: character has no faction");
		return;
	end;

	if ally:name() == player:name() then
		ba_log("borrow aborted: character already belongs to the player");
		return;
	end;

	if not ba_call(function() return cm:char_is_agent(char); end, "char_is_agent(borrow)") then
		ba_log("borrow aborted: selected character is not an agent");
		return;
	end;

	if char:is_wounded() or not char:is_alive() then
		ba_log("borrow aborted: agent is wounded or dead");
		return;
	end;

	if not ba_is_allied(player, ally) then
		ba_log("borrow aborted: " .. ally:name() .. " is not an ally");
		return;
	end;

	local details = ba_call(function()
		return char:character_details();
	end, "character_details(borrow)");

	local unique = false;
	if details then
		unique = ba_call(function()
			return details:is_unique();
		end, "is_unique(borrow)") == true;
	end;

	local rank = char:rank();
	local cost = ba_cost_for(rank, unique);

	local current = ba_get_allegiance(player, ally);
	if current == nil then
		ba_log("borrow aborted: could not read allegiance");
		return;
	end;

	ba_log(string.format("cost=%d rank=%s unique=%s allegiance=%.1f",
		cost, tostring(rank), tostring(unique), current));

	if current + 0.001 < cost then
		ba_log(string.format("borrow aborted: not enough allegiance (have %.1f, need %d)", current, cost));
		return;
	end;

	local snap = ba_snapshot(char);
	if not snap then
		ba_log("borrow aborted: snapshot failed");
		return;
	end;

	-- 普通事务官：优先原角色改阵营 + 从军队摘出
	if not snap.unique then
		if ba_reassign_detach_transfer(player, ally, char, snap, cost, current) then
			return;
		end;
		ba_log("borrow: reassign/detach path failed, falling back to clone");

		local new_char = ba_spawn_clone(player, snap);
		if not new_char then
			ba_log("borrow aborted: could not create the new agent");
			return;
		end;
		ba_finish_borrow(player, ally, snap, char, new_char, cost, current, false);
		return;
	end;

	-- 传奇事务官：保持原来的 unique 分支逻辑
	ba_log("unique agent path");
	local new_char = ba_spawn_clone(player, snap);
	if new_char then
		ba_finish_borrow(player, ally, snap, char, new_char, cost, current, false);
		return;
	end;

	local before = ba_player_character_ids(player);
	local finished = false;

	local function finish_if_found(found, killed_first)
		if finished then
			return;
		end;
		if not found then
			if killed_first then
				ba_log("borrow FAILED: unique agent could not be created AFTER the original was removed");
			else
				ba_log("borrow aborted: unique agent could not be created; the original was not removed");
			end;
			return;
		end;
		finished = true;
		ba_finish_borrow(player, ally, snap, char, found, cost, current, killed_first);
	end;

	ba_spawn_unique(player, snap, snap.cqi, before, function(found)
		if found then
			finish_if_found(found, false);
			return;
		end;

		ba_log("unique agent refused while original alive; removing original and retrying");
		ba_kill_original(char, snap);
		ba_later(0.5, function()
			local before2 = ba_player_character_ids(player);
			ba_spawn_unique(player, snap, snap.cqi, before2, function(found2)
				finish_if_found(found2, true);
			end);
		end);
	end);
end;

----------------------------------------------------------------------
-- 入口
----------------------------------------------------------------------
function borrow_ally_agents()
	ba_refresh_settings();
	ba_log("=== v" .. BA_VERSION .. " loaded ===");
	ba_log("normal_base=" .. tostring(BA_COST_BASE_NORMAL)
		.. " per_level=" .. tostring(BA_COST_PER_LEVEL)
		.. " max=" .. tostring(BA_COST_MAX)
		.. " debug=" .. tostring(ba_debug_enabled));

	core:add_listener(
		"ba_units_panel_opened",
		"PanelOpenedCampaign",
		function(context)
			return context.string == "units_panel";
		end,
		function(context)
			ba_refresh_settings();
			ba_log("units_panel opened");
			ba_schedule_refresh(0.05);
			ba_schedule_refresh(0.30);
		end,
		true
	);

	core:add_listener(
		"ba_units_panel_closed",
		"PanelClosedCampaign",
		function(context)
			return context.string == "units_panel";
		end,
		function(context)
			ba_log("units_panel closed");
			ba_destroy_all_buttons();
		end,
		true
	);

	core:add_listener(
		"ba_character_selected",
		"CharacterSelected",
		true,
		function(context)
			ba_refresh_settings();
			ba_schedule_refresh(0.05);
			ba_schedule_refresh(0.30);
			ba_schedule_refresh(0.70);
		end,
		true
	);

	core:add_listener(
		"ba_borrow_button_clicked",
		"ComponentLClickUp",
		true,
		function(context)
			local s = context.string;
			local target = nil;

			-- 旧式命名按钮：按名字匹配
			if type(s) == "string" and string.sub(s, 1, #BA_BUTTON_PREFIX) == BA_BUTTON_PREFIX then
				local cqi = tonumber(string.sub(s, #BA_BUTTON_PREFIX + 1));
				if cqi then
					target = { cqi = cqi };
				end;
			end;

			-- 圆形图标按钮的 id 固定是模板里的 round_extra_small_button，
			-- 不能用名字区分，所以用鼠标悬停判断点的是哪一个。
			if not target then
				for name, rec in pairs(ba_active_buttons) do
					if is_uicomponent(rec.component) then
						local ok, over = pcall(function()
							return rec.component:IsMouseOverChildren();
						end);
						if ok and over then
							target = rec;
							break;
						end;
					end;
				end;
			end;

			if not target then
				return;
			end;

			ba_log("button clicked: " .. tostring(s) .. " -> cqi " .. tostring(target.cqi));

			cm:callback(function()
				ba_borrow_agent(target.cqi);
			end, 0);
		end,
		true
	);

	core:add_listener(
		"ba_ui_click_refresh",
		"ComponentLClickUp",
		true,
		function(context)
			ba_schedule_refresh(0.05);
		end,
		true
	);

	cm:callback(function()
		ba_log("campaign tick ok; ui root found: " .. tostring(core:get_ui_root() ~= nil));
	end, 1);

	-- 兜底轮询：有些选中方式不触发面板/选择事件
	local function ba_poll()
		ba_refresh_settings();
		ba_refresh();
		ba_later(1.2, ba_poll);
	end;
	ba_later(1.2, ba_poll);
end;
