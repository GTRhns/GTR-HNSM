#include <amxmodx>
#include <amxmisc>
#include <fakemeta>
#include <reapi>
#include <hnsm>

/* ============================================================================
 *  HNSM Fly - last CT satchel teleport (ported from HnsSatchelTeleport 2.1.2)
 *
 *  - Works in public (HS_IDLE) and live mix (HS_LIVE).
 *  - Auto map rule mirrors the main servers: boost maps on, skill maps off,
 *    other maps off. hnsm_fly 2 forces it on, 0 turns it off.
 *  - The last living CT gets a smoke grenade; after throwing it he can press
 *    attack (IN_ATTACK / IN_ATTACK2) to teleport to it and inherit speed.
 *  - Giving is retried by a permanent 0.5s timer and reset on every round
 *    restart, so the "sometimes no grenade" race cannot happen.
 * ========================================================================== */

#define PLUGIN_NAME     "HNSM Fly"
#define PLUGIN_VERSION  "1.0.0"
#define PLUGIN_AUTHOR   "HNSM"

#define EXPLODE_SOUND        "weapons/explode4.wav"
#define SMOKE_GROUND_OFFSET  6
#define VOID_Z               -2000.0
#define HUD_TASK             52101
#define TICK_TASK            52102
#define SATCHEL_NADE_KEY     0x53544348

new const Float:g_sign[4][2] =
{
	{1.0, 1.0}, {1.0, -1.0}, {-1.0, -1.0}, {-1.0, 1.0}
};

new g_pFly, g_pDuration, g_pCooldown;
new g_iMapType;                      // 0 default, 1 skill, 2 boost
new g_iNadeEnt[MAX_PLAYERS + 1];
new bool:g_bHasSatchel[MAX_PLAYERS + 1];
new bool:g_bNadeThrown[MAX_PLAYERS + 1];
new bool:g_bGivenThisRound[MAX_PLAYERS + 1];
new Float:g_fLastUseTime[MAX_PLAYERS + 1];
new bool:g_bWasAllowed;

public plugin_precache()
{
	precache_sound(EXPLODE_SOUND);
}

public plugin_init()
{
	register_plugin(PLUGIN_NAME, PLUGIN_VERSION, PLUGIN_AUTHOR);
	register_dictionary("hnsm.txt");

	g_pFly      = register_cvar("hnsm_fly", "1");          // 0 off, 1 auto, 2 force on
	g_pDuration = register_cvar("hnsm_fly_duration", "5");
	g_pCooldown = register_cvar("hnsm_fly_cooldown", "30");

	RegisterHookChain(RG_CBasePlayer_Spawn, "OnPlayerSpawn", true);
	RegisterHookChain(RG_CBasePlayer_Killed, "OnPlayerKilled", true);
	RegisterHookChain(RG_ThrowSmokeGrenade, "OnThrowSmoke", true);
	RegisterHookChain(RG_CGrenade_ExplodeSmokeGrenade, "OnExplodeSmoke", false);
	RegisterHookChain(RG_CSGameRules_RestartRound, "OnRoundRestart", true);

	register_forward(FM_CmdStart, "OnCmdStart");
	register_event("DeathMsg", "Event_DeathMsg", "a");

	register_clcmd("say /fly", "CmdStatus");
	register_clcmd("say_team /fly", "CmdStatus");
	register_clcmd("say /satchel", "CmdStatus");
	register_clcmd("say_team /satchel", "CmdStatus");

	set_task(0.5, "Task_Tick", TICK_TASK, _, _, "b");
}

public plugin_cfg()
{
	LoadMapType();
}

public client_disconnected(id)
{
	CleanupPlayer(id, false);
}

public hnsm_state_changed(old_state, new_state)
{
	if (old_state == new_state)
		return;

	if (new_state != HS_IDLE && new_state != HS_LIVE)
		CleanupAll(true);
}

public hnsm_round_start(round, t_team)
{
	#pragma unused round, t_team
	ResetRound();
}

public OnRoundRestart()
{
	ResetRound();
	return HC_CONTINUE;
}

public OnPlayerSpawn(id)
{
	if (is_user_alive(id))
		CleanupPlayer(id, false);
	return HC_CONTINUE;
}

public OnPlayerKilled(victim)
{
	CleanupPlayer(victim, true);
	return HC_CONTINUE;
}

public Event_DeathMsg()
{
	new victim = read_data(2);
	CleanupPlayer(victim, true);
}

public OnThrowSmoke(id, Float:vecStart[3], Float:vecVelocity[3], Float:time, const usEvent)
{
	if (!IsAllowed() || id < 1 || id > MaxClients || !is_user_alive(id))
		return HC_CONTINUE;
	if (TeamName:get_member(id, m_iTeam) != TEAM_CT)
		return HC_CONTINUE;
	if (!g_bHasSatchel[id] || g_bNadeThrown[id])
		return HC_CONTINUE;

	new ent = GetHookChainReturn(ATYPE_INTEGER);
	if (is_nullent(ent)) {
		// failed throw: let the next tick give/validate the smoke again
		g_bHasSatchel[id] = false;
		g_bGivenThisRound[id] = false;
		return HC_CONTINUE;
	}

	MarkSatchelNade(ent);
	g_iNadeEnt[id] = ent;
	g_bNadeThrown[id] = true;

	new szMsg[128];
	HnsmText(id, "FLY_THROWN", szMsg, charsmax(szMsg));
	client_print(id, print_center, "%s", szMsg);
	remove_task(id + HUD_TASK);
	new ticks = get_pcvar_num(g_pDuration) * 5;
	if (ticks < 1)
		ticks = 1;
	set_task(0.2, "TaskHud", id + HUD_TASK, _, _, "b", ticks);
	return HC_CONTINUE;
}

public OnExplodeSmoke(ent)
{
	if (is_nullent(ent))
		return HC_CONTINUE;
	if (IsSatchelMarked(ent))
		return HC_SUPERCEDE;

	for (new i = 1; i <= MaxClients; i++)
	{
		if (g_bNadeThrown[i] && g_iNadeEnt[i] == ent)
			return HC_SUPERCEDE;
	}
	return HC_CONTINUE;
}

public TaskHud(taskid)
{
	new id = taskid - HUD_TASK;
	if (id < 1 || id > MaxClients || !is_user_alive(id) || !g_bNadeThrown[id] || !IsOurNade(g_iNadeEnt[id]))
	{
		remove_task(taskid);
		return;
	}

	set_dhudmessage(0, 255, 255, -1.0, 0.85, 0, 0.0, 0.25, 0.0, 0.0);
	new szMsg[128];
	HnsmText(id, "FLY_PLACED", szMsg, charsmax(szMsg));
	show_dhudmessage(id, "%s", szMsg);
}

public Task_Tick()
{
	new bool:bAllowed = IsAllowed();

	if (!bAllowed)
	{
		if (g_bWasAllowed)
			CleanupAll(true);
		g_bWasAllowed = false;
		return;
	}
	g_bWasAllowed = true;

	new iCTCount, iLastCT;
	for (new i = 1; i <= MaxClients; i++)
	{
		if (!isRealCT(i))
			continue;
		iCTCount++;
		iLastCT = i;
	}

	if (iCTCount != 1 || iLastCT < 1)
		return;

	if (g_bNadeThrown[iLastCT])
	{
		if (!IsOurNade(g_iNadeEnt[iLastCT]))
		{
			CleanupPlayer(iLastCT, true);
			g_bGivenThisRound[iLastCT] = false;
		}
		return;
	}

	if (!g_bHasSatchel[iLastCT])
	{
		if (g_bGivenThisRound[iLastCT])
			return;
		new iCooldown = get_pcvar_num(g_pCooldown);
		if (g_fLastUseTime[iLastCT] > 0.0 && get_gametime() - g_fLastUseTime[iLastCT] < float(iCooldown))
			return;
		GiveSatchel(iLastCT);
	}
	else if (rg_get_user_bpammo(iLastCT, WEAPON_SMOKEGRENADE) < 1)
	{
		// keep the satchel reliable even if the grenade was dropped/lost
		rg_give_item(iLastCT, "weapon_smokegrenade");
		rg_set_user_bpammo(iLastCT, WEAPON_SMOKEGRENADE, 1);
	}
}

GiveSatchel(id)
{
	g_bHasSatchel[id] = true;
	g_bGivenThisRound[id] = true;

	if (rg_get_user_bpammo(id, WEAPON_SMOKEGRENADE) < 1)
	{
		rg_give_item(id, "weapon_smokegrenade");
		rg_set_user_bpammo(id, WEAPON_SMOKEGRENADE, 1);
	}

	set_dhudmessage(0, 255, 255, -1.0, 0.30, 0, 0.0, 4.0, 0.5, 0.5);
	new szMsg[128];
	HnsmText(id, "FLY_LAST_CT", szMsg, charsmax(szMsg));
	show_dhudmessage(id, "%s", szMsg);
	client_print(id, print_center, "%s", szMsg);
}

public OnCmdStart(id, uc_handle)
{
	if (!IsAllowed() || !is_user_alive(id) || !g_bNadeThrown[id])
		return FMRES_IGNORED;
	if (TeamName:get_member(id, m_iTeam) != TEAM_CT)
		return FMRES_IGNORED;

	new ent = g_iNadeEnt[id];
	if (!IsOurNade(ent))
	{
		CleanupPlayer(id, true);
		return FMRES_IGNORED;
	}

	new buttons = get_uc(uc_handle, UC_Buttons);
	if (buttons & (IN_ATTACK | IN_ATTACK2))
	{
		buttons &= ~(IN_ATTACK | IN_ATTACK2);
		set_uc(uc_handle, UC_Buttons, buttons);
		TeleportPlayer(id, ent);
	}
	return FMRES_IGNORED;
}

TeleportPlayer(id, ent)
{
	new Float:vOrigin[3], Float:vVelocity[3];
	get_entvar(ent, var_origin, vOrigin);
	get_entvar(ent, var_velocity, vVelocity);

	if (vOrigin[2] < VOID_Z || engfunc(EngFunc_PointContents, vOrigin) == CONTENTS_SKY)
	{
		FailTeleport(id);
		return;
	}

	new Float:mins[3];
	get_entvar(id, var_mins, mins);
	vOrigin[2] -= mins[2] + SMOKE_GROUND_OFFSET;

	new hull = (get_entvar(id, var_flags) & FL_DUCKING) ? HULL_HEAD : HULL_HUMAN;
	new bool:bOk = false;

	if (is_hull_vacant(vOrigin, hull))
	{
		engfunc(EngFunc_SetOrigin, id, vOrigin);
		bOk = true;
	}
	else
	{
		new Float:vec[3];
		vec[2] = vOrigin[2];
		for (new i = 0; i < 4; i++)
		{
			vec[0] = vOrigin[0] - mins[0] * g_sign[i][0];
			vec[1] = vOrigin[1] - mins[1] * g_sign[i][1];
			if (is_hull_vacant(vec, hull))
			{
				engfunc(EngFunc_SetOrigin, id, vec);
				bOk = true;
				break;
			}
		}
	}

	if (!bOk)
	{
		FailTeleport(id);
		return;
	}

	set_entvar(id, var_velocity, vVelocity);
	g_fLastUseTime[id] = get_gametime();

	if (is_user_alive(id))
		rg_remove_item(id, "weapon_smokegrenade", false);

	CleanupPlayer(id, true);

	if (is_user_connected(id))
		engfunc(EngFunc_EmitSound, id, CHAN_STATIC, EXPLODE_SOUND, VOL_NORM, ATTN_NORM, 0, PITCH_NORM);

	set_dhudmessage(0, 255, 100, -1.0, 0.30, 0, 0.0, 3.0, 0.5, 0.5);
	new szMsg[128];
	HnsmText(id, "FLY_TELE_OK", szMsg, charsmax(szMsg));
	show_dhudmessage(id, "%s", szMsg);
}

FailTeleport(id)
{
	set_dhudmessage(255, 50, 50, -1.0, 0.35, 0, 0.0, 3.0, 0.5, 0.5);
	new szMsg[128];
	HnsmText(id, "FLY_LOCKED", szMsg, charsmax(szMsg));
	show_dhudmessage(id, "%s", szMsg);
	if (is_user_alive(id))
		rg_remove_item(id, "weapon_smokegrenade", false);
	CleanupPlayer(id, true);
}

CleanupAll(bool:removeNade)
{
	for (new i = 1; i <= MaxClients; i++)
	{
		CleanupPlayer(i, removeNade);
		g_bGivenThisRound[i] = false;
	}
}

ResetRound()
{
	for (new i = 1; i <= MaxClients; i++)
	{
		CleanupPlayer(i, true);
		g_fLastUseTime[i] = 0.0;
		g_bGivenThisRound[i] = false;
	}
}

CleanupPlayer(id, bool:removeNade)
{
	if (id < 1 || id > MaxClients)
		return;

	remove_task(id + HUD_TASK);

	if (removeNade && g_iNadeEnt[id] && !is_nullent(g_iNadeEnt[id]) && IsOurNade(g_iNadeEnt[id]))
		set_entvar(g_iNadeEnt[id], var_flags, get_entvar(g_iNadeEnt[id], var_flags) | FL_KILLME);

	g_bHasSatchel[id] = false;
	g_bNadeThrown[id] = false;
	g_iNadeEnt[id] = 0;
}

MarkSatchelNade(ent)
{
	if (is_nullent(ent))
		return;
	set_entvar(ent, var_iuser2, SATCHEL_NADE_KEY);
	set_entvar(ent, var_dmgtime, get_gametime() + 99999.0);
}

bool:IsSatchelMarked(ent)
{
	if (is_nullent(ent))
		return false;
	return get_entvar(ent, var_iuser2) == SATCHEL_NADE_KEY;
}

bool:IsOurNade(ent)
{
	if (is_nullent(ent))
		return false;
	new szClass[32];
	get_entvar(ent, var_classname, szClass, charsmax(szClass));
	if (!equal(szClass, "grenade"))
		return false;
	if (IsSatchelMarked(ent))
		return true;
	for (new i = 1; i <= MaxClients; i++)
	{
		if (g_iNadeEnt[i] == ent)
			return true;
	}
	return GetGrenadeType(ent) == WEAPON_SMOKEGRENADE;
}

bool:isRealCT(id)
{
	if (id < 1 || id > MaxClients || !is_user_connected(id) || is_user_hltv(id) || !is_user_alive(id))
		return false;
	if (TeamName:get_member(id, m_iTeam) != TEAM_CT)
		return false;
	if (get_entvar(id, var_deadflag) != DEAD_NO)
		return false;
	if (Float:get_entvar(id, var_health) < 1.0)
		return false;
	if (get_entvar(id, var_iuser1) != 0)
		return false;
	return true;
}

bool:IsAllowed()
{
	new mode = get_pcvar_num(g_pFly);
	if (mode <= 0)
		return false;
	if (mode >= 2)
		return true;

	new st = hnsm_get_state();
	if (st != HS_IDLE && st != HS_LIVE)
		return false;

	return g_iMapType == 2;
}

bool:is_hull_vacant(const Float:origin[3], hull)
{
	new tr = 0;
	engfunc(EngFunc_TraceHull, origin, origin, 0, hull, 0, tr);
	return !get_tr2(tr, TR_StartSolid) && !get_tr2(tr, TR_AllSolid) && get_tr2(tr, TR_InOpen);
}

LoadMapType()
{
	g_iMapType = 0;

	new map[32], path[160];
	get_mapname(map, charsmax(map));
	get_localinfo("amxx_configsdir", path, charsmax(path));
	format(path, charsmax(path), "%s/hnsm/maps.ini", path);

	new fp = fopen(path, "rt");
	if (!fp)
		return;

	new line[160], section[24], secName[24], curType = 0;
	while (!feof(fp))
	{
		fgets(fp, line, charsmax(line));
		trim(line);
		if (line[0] == EOS || line[0] == ';' || line[0] == '/' || line[0] == '#')
			continue;

		if (line[0] == '[')
		{
			if (ExtractSection(line, section, charsmax(section)))
			{
				copy(secName, charsmax(secName), section);
				if (equali(secName, "skill"))
					curType = 1;
				else if (equali(secName, "boost"))
					curType = 2;
				else
					curType = 0;
			}
			continue;
		}

		parse(line, section, charsmax(section));
		if (section[0] && equali(section, map))
			g_iMapType = curType;
	}
	fclose(fp);
}

bool:ExtractSection(const line[], out[], len)
{
	if (line[0] != '[')
		return false;

	new i = 1, j = 0;
	while (line[i] && line[i] != ']' && j < len - 1)
		out[j++] = line[i++];
	if (line[i] != ']')
		return false;
	out[j] = EOS;
	trim(out);
	return out[0] != EOS;
}

public CmdStatus(id)
{
	new s[32], a[32], msg[160];
	switch (get_pcvar_num(g_pFly))
	{
		case 0: HnsmText(id, "TM_OFF", s, charsmax(s));
		case 2: HnsmText(id, "FLY_STATE_FORCE", s, charsmax(s));
		default: HnsmText(id, "FLY_STATE_AUTO", s, charsmax(s));
	}
	HnsmText(id, IsAllowed() ? "FLY_ACTIVE" : "FLY_INACTIVE", a, charsmax(a));
	HnsmTextFmt(id, "FLY_STATUS_FMT", msg, charsmax(msg), "", s, a);
	client_print(id, print_chat, "[HNSM] %s", msg);
	return PLUGIN_HANDLED;
}
