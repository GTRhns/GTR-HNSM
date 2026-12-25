#include <amxmodx>
#include <amxmisc>
#include <cstrike>
#include <fun>
#include <fakemeta>
#include <reapi>
#include <colorchat>

#define HNSM_TRAIN_PLUGIN
#include <hnsm_training>
#include <hnsm>

#define PLUGIN "HNSM Training"
#define VERSION "1.0"
#define AUTHOR "HNSM"

new bool:g_checkpoint[33];
new Float:g_checkpoint_pos[33][3];
new bool:g_hook_held[33];
new HookChain:g_pm_move;

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);
	register_dictionary("hnsm.txt");
	register_clcmd("say /training", "Train_Menu");
	register_clcmd("say_team /training", "Train_Menu");
	register_clcmd("say /train", "Train_Menu");
	register_clcmd("say_team /train", "Train_Menu");
	register_menucmd(register_menuid("HnsmTrainMenu"), 1023, "TrainKey");
	g_pm_move = RegisterHookChain(RG_PM_Move, "PM_HookFly", true);
}

public plugin_natives()
{
	register_library("hnsm_train");
	register_native("hnsm_train_allowed", "Native_Allowed");
	register_native("hnsm_train_is_noclip", "Native_IsNoclip");
	register_native("hnsm_train_set_noclip", "Native_SetNoclip");
	register_native("hnsm_train_save", "Native_Save");
	register_native("hnsm_train_load", "Native_Load");
	register_native("hnsm_train_respawn", "Native_Respawn");
	register_native("hnsm_train_nade", "Native_Nade");
	register_native("hnsm_train_hook_press", "Native_HookPress");
	register_native("hnsm_train_hook_release", "Native_HookRelease");
}

public client_disconnected(id)
{
	g_hook_held[id] = false;
	g_checkpoint[id] = false;
}

public hnsm_state_changed(old_state, new_state)
{
	#pragma unused old_state, new_state
	for (new id = 1; id <= MaxClients; id++)
	{
		if (!is_user_connected(id))
			continue;
		g_hook_held[id] = false;
		if (is_user_alive(id) && Native_IsNoclipFor(id))
			SetTrainingNoclip(id, false);
	}
}

public bool:Native_Allowed()
{
	new st = hnsm_get_state();
	if (st == HS_PAUSED)
		return true;
	if (st == HS_IDLE)
		return bool:hnsm_in_training();
	return false;
}

bool:TrainingAllowed(id, bool:notify = true)
{
	if (Native_Allowed())
		return true;
	if (notify)
		ColorChat(id, BLUE, "^4[Mix]^1 %L", id, "TRN_BLOCKED");
	return false;
}

public bool:Native_IsNoclip()
{
	new id = get_param(1);
	if (id < 1 || id > MaxClients || !is_user_connected(id))
		return false;
	return bool:(pev(id, pev_movetype) == MOVETYPE_NOCLIP);
}

public Native_SetNoclip()
{
	new id = get_param(1);
	if (id < 1 || id > MaxClients || !is_user_connected(id))
		return 0;
	SetTrainingNoclip(id, bool:get_param(2));
	return 1;
}

SetTrainingNoclip(id, bool:on)
{
	if (on)
	{
		set_pev(id, pev_movetype, MOVETYPE_NOCLIP);
		set_user_noclip(id, 1);
		set_pev(id, pev_solid, SOLID_NOT);
	}
	else
	{
		g_hook_held[id] = false;
		set_pev(id, pev_movetype, MOVETYPE_WALK);
		set_user_noclip(id, 0);
		set_pev(id, pev_solid, SOLID_SLIDEBOX);
		set_pev(id, pev_flags, pev(id, pev_flags) | FL_DUCKING);
	}
}

public Native_Save()
{
	new id = get_param(1);
	return SaveTrainingPoint(id);
}

SaveTrainingPoint(id)
{
	if (!TrainingAllowed(id) || !is_user_alive(id))
	{
		if (is_user_connected(id) && !is_user_alive(id))
			ColorChat(id, BLUE, "%s %L", "^4[Mix]^1", id, "TRN_SAVE_ALIVE");
		return 0;
	}
	pev(id, pev_origin, g_checkpoint_pos[id]);
	g_checkpoint_pos[id][2] += 5.0;
	g_checkpoint[id] = true;
	ColorChat(id, BLUE, "%s %L", "^4[Mix]^1", id, "TRN_SAVED");
	return 1;
}

public Native_Load()
{
	return LoadTrainingPoint(get_param(1));
}

LoadTrainingPoint(id)
{
	
	if (!TrainingAllowed(id) || !is_user_alive(id))
	{
		if (is_user_connected(id) && !is_user_alive(id))
			ColorChat(id, BLUE, "%s %L", "^4[Mix]^1", id, "TRN_LOAD_ALIVE");
		return 0;
	}
	if (!g_checkpoint[id])
	{
		ColorChat(id, BLUE, "%s %L", "^4[Mix]^1", id, "TRN_NO_CP");
		return 0;
	}
	set_pev(id, pev_velocity, Float:{0.0, 0.0, 0.0});
	engfunc(EngFunc_SetOrigin, id, g_checkpoint_pos[id]);
	set_pev(id, pev_flags, pev(id, pev_flags) | FL_DUCKING);
	engfunc(EngFunc_SetSize, id, Float:{-16.0, -16.0, -18.0}, Float:{16.0, 16.0, 18.0});
	ColorChat(id, BLUE, "%s %L", "^4[Mix]^1", id, "TRN_LOADED");
	return 1;
}

public Native_Respawn()
{
	return RespawnTrainingPlayer(get_param(1));
}

RespawnTrainingPlayer(id)
{
	if (!TrainingAllowed(id) || !is_user_connected(id) || is_user_connecting(id))
		return 0;
	new CsTeams:team = cs_get_user_team(id);
	if (team != CS_TEAM_T && team != CS_TEAM_CT)
		return 0;
	rg_round_respawn(id);
	return 1;
}

public Native_Nade()
{
	return GiveTrainingNade(get_param(1), bool:get_param(2));
}

GiveTrainingNade(id, bool:flash)
{
	if (!TrainingAllowed(id) || !is_user_alive(id))
		return 0;
	if (flash)
	{
		rg_give_item(id, "weapon_flashbang");
		rg_set_user_bpammo(id, CSW_FLASHBANG, 1);
	}
	else
	{
		rg_give_item(id, "weapon_smokegrenade");
	}
	return 1;
}

public bool:Native_HookPress()
{
	return bool:HookPress(get_param(1));
}

public pub_train_hook_press(id)
{
	return HookPress(id);
}

HookPress(id)
{
	if (!is_user_alive(id) || !Native_IsNoclipFor(id))
		return 0;
	g_hook_held[id] = true;
	return 1;
}

bool:Native_IsNoclipFor(id)
{
	return bool:(pev(id, pev_movetype) == MOVETYPE_NOCLIP);
}

public Native_HookRelease()
{
	return HookRelease(get_param(1));
}

public pub_train_hook_release(id)
{
	return HookRelease(id);
}

HookRelease(id)
{
	if (id >= 1 && id <= 32)
		g_hook_held[id] = false;
	return 1;
}

public PM_HookFly(const PlayerMove:pmove, server)
{
	#pragma unused pmove, server
	new id = get_pmove(pm_player_index) + 1;
	if (id < 1 || id > MaxClients || !g_hook_held[id] || get_pmove(pm_movetype) != MOVETYPE_NOCLIP)
		return;
	new speed = get_cvar_num("hns_hook_speed");
	if (speed < 1)
		speed = 800;
	new Float:velocity[3];
	velocity_by_aim(id, speed, velocity);
	set_pmove(pm_velocity, velocity);
}

public hnsm_train_clear_all()
{
	for (new id = 1; id <= MaxClients; id++)
	{
		if (!is_user_connected(id))
			continue;
		g_hook_held[id] = false;
		if (Native_IsNoclipFor(id))
			SetTrainingNoclip(id, false);
	}
	return 1;
}

public hnsm_train_toggle_noclip(id)
{
	if (!TrainingAllowed(id) || !is_user_alive(id))
		return PLUGIN_HANDLED;
	new bool:on = !Native_IsNoclipFor(id);
	SetTrainingNoclip(id, on);
	new st[16];
	if (!LookupLangKey(st, charsmax(st), on ? "TM_ON" : "TM_OFF", id) || !st[0])
		copy(st, charsmax(st), on ? "ON" : "OFF");
	ColorChat(id, GREEN, "^4[Mix]^1 %L: %s", id, "TRN_NOCLIP_LABEL", st);
	return PLUGIN_HANDLED;
}

public Train_Menu(id)
{
	if (!is_user_connected(id))
		return PLUGIN_HANDLED;
	if (!TrainingAllowed(id))
		return PLUGIN_HANDLED;
	new buf[512], n, on, st[16];
	on = Native_IsNoclipFor(id);
	if (!LookupLangKey(st, charsmax(st), on ? "TM_ON" : "TM_OFF", id) || !st[0])
		copy(st, charsmax(st), on ? "ON" : "OFF");
	n = formatex(buf, charsmax(buf), "\r%L^n", id, "TRN_MENU_TITLE");
	n += formatex(buf[n], charsmax(buf) - n, "\r1. \w%L^n", id, "TRN_MENU_SAVE");
	n += formatex(buf[n], charsmax(buf) - n, "\r2. \w%L^n", id, "TRN_MENU_LOAD");
	n += formatex(buf[n], charsmax(buf) - n, "\r3. \w%L \y[%s]^n", id, "TRN_MENU_NOCLIP", st);
	n += formatex(buf[n], charsmax(buf) - n, "\w────────────^n");
	n += formatex(buf[n], charsmax(buf) - n, "\r4. \w%L^n", id, "TRN_MENU_RESPAWN");
	n += formatex(buf[n], charsmax(buf) - n, "\r5. \w%L^n", id, "TRN_MENU_FLASH");
	n += formatex(buf[n], charsmax(buf) - n, "\r6. \w%L^n", id, "TRN_MENU_SMOKE");
	n += formatex(buf[n], charsmax(buf) - n, "\w────────────^n");
	n += formatex(buf[n], charsmax(buf) - n, "\r0. \w%L^n", id, "COMMON_CLOSE");
	show_menu(id, MENU_KEY_1|MENU_KEY_2|MENU_KEY_3|MENU_KEY_4|MENU_KEY_5|MENU_KEY_6|MENU_KEY_0, buf, -1, "HnsmTrainMenu");
	return PLUGIN_HANDLED;
}

public TrainKey(id, key)
{
	if (!is_user_connected(id) || !TrainingAllowed(id) || key == 9)
		return PLUGIN_HANDLED;
	switch (key)
	{
		case 0: SaveTrainingPoint(id);
		case 1: LoadTrainingPoint(id);
		case 2: hnsm_train_toggle_noclip(id);
		case 3: RespawnTrainingPlayer(id);
		case 4: GiveTrainingNade(id, true);
		case 5: GiveTrainingNade(id, false);
	}
	Train_Menu(id);
	return PLUGIN_HANDLED;
}
