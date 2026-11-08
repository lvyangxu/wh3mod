--====================================================================--
--  借调盟友事务官 - MCT 设置页
--  (script/mct/settings/borrow_ally_agents_settings.lua)
--====================================================================--
--  MCT 会自动加载 script/mct/settings/ 下的所有 *.lua，所以本文件
--  不需要入口函数。
--
--  主脚本通过下面的方式读取设置：
--
--      get_mct():get_mod_by_key("borrow_ally_agents")
--               :get_option_by_key("borrow_debug")
--               :get_selected_setting()
--
--  这里的 mod key / option key 必须和
--  script/campaign/mod/borrow_ally_agents.lua 里的常量一致。
--====================================================================--

-- MCT 是可选的：没装 MCT 时 get_mct 为 nil，直接退出，
-- 主脚本会使用内置默认值（日志关）。
if not get_mct then
	return;
end;

local mct = get_mct();

local mod = mct:register_mod("borrow_ally_agents");
mod:set_title("借调盟友事务官");
-- 不调用 set_author()：MCT 只有在 author 非空时才会创建 "Created by:" 行，
-- 这样配置页只显示 Mod 名字。
mod:set_description("选中盟友军队后，在事务官兵牌下方显示「借调」按钮，点击消耗臣道点数把该事务官转到玩家派系。传奇事务官同样可以借调。");

local debug_log = mod:add_new_option("borrow_debug", "checkbox");
debug_log:set_default_value(false);
debug_log:set_text("输出借调调试日志");
debug_log:set_tooltip_text("开启后把按钮生成、兵牌上下文、费用、臣道点数、生成/复制/删除每一步写入 lua_mod_log.txt（前缀 [BorrowAgent]）。测试阶段默认开启；正式发布时可默认关闭。");
