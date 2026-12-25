#include <amxmodx>
#include <amxmisc>
#include <fakemeta>
#include <cstrike>
#include <fun>
#include <hamsandwich>

#define PLUGIN "HNSM AI Bot"
#define VERSION "1.0"
#define MAX_BOTS 8
#define MOVE_SPEED 260.0

new g_iBot[MAX_BOTS];
new bool:g_bMove[MAX_BOTS];
new Float:g_flDest[MAX_BOTS][3];
new g_iLastGround[MAX_BOTS];
new Float:g_flDuckUntil[MAX_BOTS];
new g_iBoostRole[MAX_BOTS];
new g_iBoostMate[MAX_BOTS];
new Float:g_flBoostStand[MAX_BOTS];
new g_iBoostPhase[MAX_BOTS];
new g_iBoostTick[MAX_BOTS];
new Float:g_flSpeed[MAX_BOTS];
new g_iFrame;
new bool:g_bInput[MAX_BOTS];
new Float:g_flFmove[MAX_BOTS];
new Float:g_flSmove[MAX_BOTS];
new g_iHold[MAX_BOTS];
new g_iSkill[MAX_BOTS];
new g_iSkillPhase[MAX_BOTS];
new g_iAirTick[MAX_BOTS];
new Float:g_flFace[MAX_BOTS];
new g_iRelief[MAX_BOTS];

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, "HNSM");
	register_library("hnsm_aibot");

	register_srvcmd("hnsm_bot_add", "CmdAdd");
	register_srvcmd("hnsm_bot_kick", "CmdKick");
	register_srvcmd("hnsm_bot_move", "CmdMove");
	register_srvcmd("hnsm_bot_stop", "CmdStop");
	register_srvcmd("hnsm_bot_info", "CmdInfo");
	register_srvcmd("hnsm_bot_boost", "CmdBoost");
	register_srvcmd("hnsm_bot_input", "CmdInput");
	register_srvcmd("hnsm_bot_lj", "CmdLj");
	register_srvcmd("hnsm_bot_bhop", "CmdBhop");
	register_srvcmd("hnsm_bot_stuck_relief", "CmdRelief");
	register_concmd("hnsm_bot_add", "CmdAdd", ADMIN_RCON, "[name] [t|ct]");
	register_concmd("hnsm_bot_kick", "CmdKick", ADMIN_RCON, "[name|all]");
	register_concmd("hnsm_bot_move", "CmdMove", ADMIN_RCON, "<name> <x> <y> <z>");
	register_concmd("hnsm_bot_stop", "CmdStop", ADMIN_RCON, "<name|all>");
	register_concmd("hnsm_bot_info", "CmdInfo", ADMIN_RCON, "[name|all]");
	register_concmd("hnsm_bot_boost", "CmdBoost", ADMIN_RCON, "<base> <rider>");
	register_concmd("hnsm_bot_input", "CmdInput", ADMIN_RCON, "<name> <fmove> <smove> <buttons> [yaw]");
	register_concmd("hnsm_bot_lj", "CmdLj", ADMIN_RCON, "<name> [yaw]");
	register_concmd("hnsm_bot_bhop", "CmdBhop", ADMIN_RCON, "<name> [yaw]");
	register_concmd("hnsm_bot_stuck_relief", "CmdRelief", ADMIN_RCON, "<name>");

	RegisterHam(Ham_Spawn, "player", "OnSpawn", 1);
	register_forward(FM_StartFrame, "OnFrame");
	for (new i = 0; i < MAX_BOTS; i++)
		g_iBoostMate[i] = -1;
	BotRescan();
}

public plugin_natives()
{
	register_native("hnsm_bot_add", "NativeAdd");
	register_native("hnsm_bot_move", "NativeMove");
	register_native("hnsm_bot_stop", "NativeStop");
}

public CmdAdd()
{
	new name[32], team[8];
	read_argv(1, name, charsmax(name));
	read_argv(2, team, charsmax(team));
	new id = BotAdd(name, team);
	if (id)
		server_print("[AIBot] added %d", id);
	else
		server_print("[AIBot] add failed");
	return PLUGIN_HANDLED;
}

public CmdKick()
{
	new name[32];
	read_argv(1, name, charsmax(name));
	if (!name[0] || equali(name, "all"))
		BotKickAll();
	else
		BotKickName(name);
	return PLUGIN_HANDLED;
}

public CmdMove()
{
	new name[32], xs[16], ys[16], zs[16];
	read_argv(1, name, charsmax(name));
	read_argv(2, xs, charsmax(xs));
	read_argv(3, ys, charsmax(ys));
	read_argv(4, zs, charsmax(zs));
	new slot = BotSlotByName(name);
	if (slot < 0)
	{
		server_print("[AIBot] no such bot");
		return PLUGIN_HANDLED;
	}
	g_flDest[slot][0] = str_to_float(xs);
	g_flDest[slot][1] = str_to_float(ys);
	g_flDest[slot][2] = str_to_float(zs);
	g_bMove[slot] = true;
	BotPrint(slot);
	return PLUGIN_HANDLED;
}

public CmdInfo()
{
	new name[32];
	read_argv(1, name, charsmax(name));
	BotRescan();
	if (!name[0] || equali(name, "all"))
	{
		new n;
		for (new i = 0; i < MAX_BOTS; i++)
		{
			if (!g_iBot[i] || !is_user_connected(g_iBot[i]))
				continue;
			BotPrint(i);
			n++;
		}
		if (!n)
			server_print("[AIBot] none");
		return PLUGIN_HANDLED;
	}
	new slot = BotSlotByName(name);
	if (slot < 0)
		server_print("[AIBot] no such bot");
	else
		BotPrint(slot);
	return PLUGIN_HANDLED;
}

public CmdStop()
{
	new name[32];
	read_argv(1, name, charsmax(name));
	if (!name[0] || equali(name, "all"))
	{
		for (new i = 0; i < MAX_BOTS; i++)
			BotClear(i);
		return PLUGIN_HANDLED;
	}
	new slot = BotSlotByName(name);
	if (slot >= 0)
		BotClear(slot);
	return PLUGIN_HANDLED;
}

public CmdBoost()
{
	new baseName[32], riderName[32];
	read_argv(1, baseName, charsmax(baseName));
	read_argv(2, riderName, charsmax(riderName));
	new base = BotSlotByName(baseName);
	new rider = BotSlotByName(riderName);
	if (base < 0 || rider < 0 || base == rider)
	{
		server_print("[AIBot] boost needs two bots");
		return PLUGIN_HANDLED;
	}
	BotClear(base);
	BotClear(rider);
	g_iBoostRole[base] = 1;
	g_iBoostMate[base] = rider;
	g_iBoostRole[rider] = 2;
	g_iBoostMate[rider] = base;
	server_print("[AIBot] boost %s lifts %s", baseName, riderName);
	return PLUGIN_HANDLED;
}

public CmdInput()
{
	new name[32];
	read_argv(1, name, charsmax(name));
	new slot = BotSlotByName(name);
	if (slot < 0)
	{
		server_print("[AIBot] no such bot");
		return PLUGIN_HANDLED;
	}
	new Float:ang[3], Float:yaw;
	pev(g_iBot[slot], pev_angles, ang);
	yaw = ang[1];
	if (read_argc() >= 6)
		yaw = read_argv_float(5);
	BotClear(slot);
	g_bInput[slot] = true;
	g_flFmove[slot] = read_argv_float(2);
	g_flSmove[slot] = read_argv_float(3);
	g_iHold[slot] = read_argv_int(4);
	g_flFace[slot] = yaw;
	server_print("[AIBot] input %s yaw %.0f", name, yaw);
	return PLUGIN_HANDLED;
}

public CmdLj()
{
	new name[32];
	read_argv(1, name, charsmax(name));
	new slot = BotSlotByName(name);
	if (slot < 0)
	{
		server_print("[AIBot] no such bot");
		return PLUGIN_HANDLED;
	}
	new Float:yaw = read_argv_float(2);
	if (read_argc() < 3)
	{
		new Float:ang[3];
		pev(g_iBot[slot], pev_angles, ang);
		yaw = ang[1];
	}
	BotClear(slot);
	g_iSkill[slot] = 1;
	g_flFace[slot] = yaw;
	server_print("[AIBot] longjump %s yaw %.0f", name, yaw);
	return PLUGIN_HANDLED;
}

public CmdBhop()
{
	new name[32];
	read_argv(1, name, charsmax(name));
	new slot = BotSlotByName(name);
	if (slot < 0)
	{
		server_print("[AIBot] no such bot");
		return PLUGIN_HANDLED;
	}
	new Float:yaw = read_argv_float(2);
	if (read_argc() < 3)
	{
		new Float:ang[3];
		pev(g_iBot[slot], pev_angles, ang);
		yaw = ang[1];
	}
	BotClear(slot);
	g_iSkill[slot] = 2;
	g_flFace[slot] = yaw;
	server_print("[AIBot] bhop %s yaw %.0f", name, yaw);
	return PLUGIN_HANDLED;
}

public CmdRelief()
{
	new name[32];
	read_argv(1, name, charsmax(name));
	new slot = BotSlotByName(name);
	if (slot < 0)
	{
		server_print("[AIBot] no such bot");
		return PLUGIN_HANDLED;
	}
	new Float:ang[3];
	pev(g_iBot[slot], pev_angles, ang);
	g_flFace[slot] = ang[1];
	g_iRelief[slot] = 80;
	server_print("[AIBot] stuck relief %s", name);
	return PLUGIN_HANDLED;
}

public NativeAdd()
{
	new name[32], team[8];
	get_string(1, name, charsmax(name));
	get_string(2, team, charsmax(team));
	return BotAdd(name, team);
}

public NativeMove()
{
	new id = get_param(1);
	new slot = BotSlotById(id);
	if (slot < 0)
		return 0;
	g_flDest[slot][0] = get_param_f(2);
	g_flDest[slot][1] = get_param_f(3);
	g_flDest[slot][2] = get_param_f(4);
	g_bMove[slot] = true;
	return 1;
}

public NativeStop()
{
	new slot = BotSlotById(get_param(1));
	if (slot < 0)
		return 0;
	g_bMove[slot] = false;
	return 1;
}

public OnSpawn(id)
{
	new slot = BotSlotById(id);
	if (slot >= 0)
		set_task(0.2, "BotArm", id);
}

public BotArm(id)
{
	if (!is_user_connected(id) || !is_user_alive(id))
		return;
	if (!user_has_weapon(id, CSW_KNIFE))
		give_item(id, "weapon_knife");
}

public OnFrame()
{
	g_iFrame++;
	for (new slot = 0; slot < MAX_BOTS; slot++)
	{
		if (!g_iBot[slot] || !is_user_alive(g_iBot[slot]))
			continue;
		BotCacheSpeed(slot);
		if (g_iRelief[slot] > 0)
			BotRelief(slot);
		else if (g_bInput[slot])
			BotInput(slot);
		else if (g_iSkill[slot] == 1)
			BotLj(slot);
		else if (g_iSkill[slot] == 2)
			BotBhop(slot);
		else if (g_iBoostRole[slot] == 1)
			BotBoost(slot);
		else if (g_iBoostRole[slot] == 2)
			continue;
		else if (g_bMove[slot])
			BotMove(slot);
	}
}

BotCacheSpeed(slot)
{
	new Float:vel[3];
	pev(g_iBot[slot], pev_velocity, vel);
	g_flSpeed[slot] = floatsqroot(vel[0] * vel[0] + vel[1] * vel[1]);
}

BotForceJump(id)
{
	new Float:vel[3];
	pev(id, pev_velocity, vel);
	vel[2] = 268.3;
	set_pev(id, pev_velocity, vel);
	set_pev(id, pev_groundentity, 0);
	set_pev(id, pev_flags, pev(id, pev_flags) & ~FL_ONGROUND);
}

BotRide(slot)
{
	new base = g_iBoostMate[slot];
	new Float:origin[3];
	pev(g_iBot[base], pev_origin, origin);
	g_flDest[slot][0] = origin[0];
	g_flDest[slot][1] = origin[1];
	g_flDest[slot][2] = origin[2] + 36.0;
	g_bMove[slot] = true;
	BotMove(slot);
}

BotMove(slot)
{
	new id = g_iBot[slot];
	new Float:origin[3];
	pev(id, pev_origin, origin);
	new Float:dx = g_flDest[slot][0] - origin[0];
	new Float:dy = g_flDest[slot][1] - origin[1];
	new Float:dz = g_flDest[slot][2] - origin[2];
	new Float:len = floatsqroot(dx * dx + dy * dy);
	if (len < 16.0 && floatabs(dz) < 28.0)
	{
		g_bMove[slot] = false;
		g_iLastGround[slot] = 0;
		return;
	}

	new Float:angles[3];
	if (len > 1.0)
		angles[1] = floatatan2(dy, dx, degrees);
	else
		pev(id, pev_angles, angles);

	new iFlags = pev(id, pev_flags);
	new iGround = iFlags & FL_ONGROUND;
	new iButtons;
	new bool:bHop;
	new Float:flSide;
	if (dz > 45.0 && len < 80.0 && iGround)
	{
		iButtons = IN_DUCK;
		g_flDuckUntil[slot] = get_gametime() + 0.35;
		bHop = true;
	}
	else if (dz > 18.0 && len < 80.0 && iGround)
		bHop = true;
	else if (len > 120.0 && dz < 18.0 && iGround && !g_iLastGround[slot])
		bHop = true;
	if (get_gametime() < g_flDuckUntil[slot])
		iButtons |= IN_DUCK;
	new Float:flMove;
	flMove = 400.0;
	if (len < 36.0)
		flMove = 0.0;
	else
		iButtons |= IN_FORWARD;
	g_iLastGround[slot] = iGround;
	engfunc(EngFunc_RunPlayerMove, id, angles, flMove, flSide, 0.0, iButtons, 0, 10);
	if (bHop)
		BotForceJump(id);
}

BotInput(slot)
{
	new id = g_iBot[slot];
	new Float:angles[3];
	angles[1] = g_flFace[slot];
	set_pev(id, pev_v_angle, angles);
	set_pev(id, pev_angles, angles);
	new raw = g_iHold[slot];
	new buttons;
	if (raw & 1)
		buttons |= IN_FORWARD;
	if (raw & 2)
		buttons |= IN_BACK;
	if (raw & 4)
		buttons |= IN_MOVELEFT;
	if (raw & 8)
		buttons |= IN_MOVERIGHT;
	if (raw & 16)
		buttons |= IN_JUMP;
	if (raw & 32)
		buttons |= IN_DUCK;
	engfunc(EngFunc_RunPlayerMove, id, angles, g_flFmove[slot], g_flSmove[slot], 0.0, buttons, 0, 10);
	if ((raw & 16) && (pev(id, pev_flags) & FL_ONGROUND))
		BotForceJump(id);
}

BotLj(slot)
{
	new id = g_iBot[slot];
	new Float:vel[3], Float:ang[3];
	pev(id, pev_velocity, vel);
	ang[1] = g_flFace[slot];
	new ong = pev(id, pev_flags) & FL_ONGROUND;
	new Float:speed = floatsqroot(vel[0] * vel[0] + vel[1] * vel[1]);
	if (!ong && !g_iSkillPhase[slot])
	{
		engfunc(EngFunc_RunPlayerMove, id, ang, 400.0, 0.0, 0.0, IN_FORWARD, 0, 10);
		return;
	}
	if (ong && !g_iSkillPhase[slot])
	{
		new buttons = IN_FORWARD;
		new bool:bHop;
		if (speed >= 390.0)
		{
			g_iSkillPhase[slot] = 1;
			bHop = true;
		}
		engfunc(EngFunc_RunPlayerMove, id, ang, 400.0, 0.0, 0.0, buttons, 0, 10);
		if (bHop)
			BotForceJump(id);
		return;
	}
	if (!ong && g_iSkillPhase[slot] == 1)
	{
		new Float:vang = floatatan2(vel[1], vel[0], degrees);
		ang[1] = vang + 70.0;
		set_pev(id, pev_v_angle, ang);
		set_pev(id, pev_angles, ang);
		engfunc(EngFunc_RunPlayerMove, id, ang, 400.0, 0.0, 0.0, IN_FORWARD, 0, 10);
		return;
	}
	g_iSkill[slot] = 0;
	g_iSkillPhase[slot] = 0;
}

BotBhop(slot)
{
	new id = g_iBot[slot];
	new Float:vel[3], Float:ang[3];
	pev(id, pev_velocity, vel);
	new ong = pev(id, pev_flags) & FL_ONGROUND;
	if (ong)
	{
		ang[1] = g_flFace[slot];
		engfunc(EngFunc_RunPlayerMove, id, ang, 400.0, 0.0, 0.0, IN_FORWARD, 0, 10);
		BotForceJump(id);
		g_iAirTick[slot] = 0;
		return;
	}
	g_iAirTick[slot]++;
	new Float:vang = floatatan2(vel[1], vel[0], degrees);
	new dir = 1;
	if ((g_iAirTick[slot] / 10) % 2)
		dir = -1;
	ang[1] = vang + 90.0 * dir;
	set_pev(id, pev_v_angle, ang);
	set_pev(id, pev_angles, ang);
	new Float:smove = 400.0 * dir;
	new buttons = IN_FORWARD | IN_MOVELEFT;
	if (dir < 0)
		buttons = IN_FORWARD | IN_MOVERIGHT;
	engfunc(EngFunc_RunPlayerMove, id, ang, 400.0, smove, 0.0, buttons, 0, 10);
}

BotBoost(slot)
{
	new mate = g_iBoostMate[slot];
	if (mate < 0 || !g_iBot[mate] || !is_user_alive(g_iBot[mate]))
	{
		BotClear(slot);
		return;
	}
	new id = g_iBot[slot];
	new other = g_iBot[mate];
	new Float:origin[3], Float:there[3], Float:angles[3];
	pev(id, pev_angles, angles);
	pev(id, pev_origin, origin);
	pev(other, pev_origin, there);
	new Float:dx = origin[0] - there[0];
	new Float:dy = origin[1] - there[1];
	new Float:hdist = floatsqroot(dx * dx + dy * dy);
	new Float:head = origin[2] + 36.0;
	switch (g_iBoostPhase[slot])
	{
		case 0:
		{
			BotSetDuck(id, 1);
			engfunc(EngFunc_RunPlayerMove, id, angles, 0.0, 0.0, 0.0, IN_DUCK, 0, 10);
			g_iBoostPhase[slot] = 1;
		}
		case 1:
		{
			BotSetDuck(id, 1);
			engfunc(EngFunc_RunPlayerMove, id, angles, 0.0, 0.0, 0.0, IN_DUCK, 0, 10);
			if (hdist > 40.0)
			{
				new Float:face[3];
				face[1] = floatatan2(dy, dx, degrees);
				engfunc(EngFunc_RunPlayerMove, other, face, 400.0, 0.0, 0.0, IN_FORWARD, 0, 10);
			}
			else
				g_iBoostPhase[slot] = 2;
		}
		case 2:
		{
			BotSetDuck(id, 1);
			engfunc(EngFunc_RunPlayerMove, id, angles, 0.0, 0.0, 0.0, IN_DUCK, 0, 10);
			if (hdist < 45.0 && there[2] > origin[2] + 20.0)
				g_iBoostPhase[slot] = 3;
			else if (there[2] < head - 5.0 && (pev(other, pev_flags) & FL_ONGROUND))
			{
				engfunc(EngFunc_RunPlayerMove, other, angles, 0.0, 0.0, 0.0, 0, 0, 10);
				BotForceJump(other);
			}
		}
		case 3:
		{
			BotSetDuck(id, 0);
			engfunc(EngFunc_RunPlayerMove, id, angles, 0.0, 0.0, 0.0, 0, 0, 10);
			g_iBoostTick[slot] = 0;
			g_iBoostPhase[slot] = 4;
		}
		case 4:
		{
			BotSetDuck(id, 0);
			engfunc(EngFunc_RunPlayerMove, id, angles, 0.0, 0.0, 0.0, 0, 0, 10);
			g_iBoostTick[slot]++;
			if (g_iBoostTick[slot] > 30)
				g_iBoostPhase[slot] = 5;
		}
		case 5:
		{
			BotSetDuck(id, 0);
			engfunc(EngFunc_RunPlayerMove, id, angles, 0.0, 0.0, 0.0, 0, 0, 10);
			engfunc(EngFunc_RunPlayerMove, other, angles, 0.0, 0.0, 0.0, 0, 0, 10);
			BotForceJump(other);
			g_iBoostPhase[slot] = 6;
		}
		default:
		{
			BotClear(slot);
			BotClear(mate);
		}
	}
}

BotClear(slot)
{
	g_bMove[slot] = false;
	g_iLastGround[slot] = 0;
	g_flDuckUntil[slot] = 0.0;
	g_iBoostRole[slot] = 0;
	g_iBoostMate[slot] = -1;
	g_flBoostStand[slot] = 0.0;
	g_iBoostPhase[slot] = 0;
	g_iBoostTick[slot] = 0;
	g_bInput[slot] = false;
	g_iSkill[slot] = 0;
	g_iSkillPhase[slot] = 0;
	g_iAirTick[slot] = 0;
	g_flSpeed[slot] = 0.0;
	g_iRelief[slot] = 0;
}

BotRelief(slot)
{
	new id = g_iBot[slot];
	new Float:angles[3];
	angles[1] = g_flFace[slot];
	new buttons;
	new Float:flMove = -400.0;
	if (g_iRelief[slot] <= 40)
	{
		angles[1] += 90.0;
		flMove = 400.0;
		buttons = IN_FORWARD;
	}
	else
		buttons = IN_BACK;
	set_pev(id, pev_v_angle, angles);
	set_pev(id, pev_angles, angles);
	engfunc(EngFunc_RunPlayerMove, id, angles, flMove, 0.0, 0.0, buttons, 0, 10);
	if (g_iRelief[slot] > 40 && (pev(id, pev_flags) & FL_ONGROUND))
		BotForceJump(id);
	g_iRelief[slot]--;
}

BotSetDuck(id, duck)
{
	set_pev(id, pev_bInDuck, duck);
	new flags = pev(id, pev_flags);
	if (duck)
		set_pev(id, pev_flags, flags | FL_DUCKING);
	else
		set_pev(id, pev_flags, flags & ~FL_DUCKING);
}

BotPrint(slot)
{
	new id = g_iBot[slot];
	new name[32], Float:origin[3];
	get_user_name(id, name, charsmax(name));
	pev(id, pev_origin, origin);
	server_print("[AIBot] %s id %d %s pos %.0f %.0f %.0f spd %.0f %s role %d", name, id, is_user_alive(id) ? "alive" : "dead", origin[0], origin[1], origin[2], g_flSpeed[slot], g_bMove[slot] ? "moving" : "idle", g_iBoostRole[slot]);
}

BotRescan()
{
	for (new id = 1; id <= MaxClients; id++)
	{
		if (!is_user_connected(id))
			continue;
		if (!(pev(id, pev_flags) & FL_FAKECLIENT))
			continue;
		if (BotSlotById(id) >= 0)
			continue;
		new slot = FreeSlot();
		if (slot < 0)
			return;
		g_iBot[slot] = id;
		g_bMove[slot] = false;
	}
}

BotAdd(const name[], const team[])
{
	new slot = FreeSlot();
	if (slot < 0)
		return 0;

	new botname[32];
	if (name[0])
		copy(botname, charsmax(botname), name);
	else
		formatex(botname, charsmax(botname), "HNS-AI-%d", slot + 1);

	new id = engfunc(EngFunc_CreateFakeClient, botname);
	if (!id)
		return 0;

	engfunc(EngFunc_FreeEntPrivateData, id);
	set_user_info(id, "model", "arctic");
	set_user_info(id, "rate", "3500");
	set_user_info(id, "cl_updaterate", "30");
	set_user_info(id, "*bot", "1");

	new reject[128];
	dllfunc(DLLFunc_ClientConnect, id, botname, "127.0.0.1", reject);
	if (!is_user_connected(id))
		return 0;

	dllfunc(DLLFunc_ClientPutInServer, id);
	set_pev(id, pev_flags, pev(id, pev_flags) | FL_FAKECLIENT);
	set_pev(id, pev_framerate, 1.0);

	new CsTeams:side = CS_TEAM_T;
	new CsInternalModel:model = CS_T_LEET;
	if (equali(team, "ct") || equali(team, "2"))
	{
		side = CS_TEAM_CT;
		model = CS_CT_URBAN;
	}
	cs_set_user_team(id, side, model);
	dllfunc(DLLFunc_Spawn, id);

	g_iBot[slot] = id;
	g_bMove[slot] = false;
	return id;
}

BotKickAll()
{
	for (new i = 0; i < MAX_BOTS; i++)
	{
		if (g_iBot[i] && is_user_connected(g_iBot[i]))
			server_cmd("kick #%d", get_user_userid(g_iBot[i]));
		g_iBot[i] = 0;
		g_bMove[i] = false;
	}
}

BotKickName(const name[])
{
	new slot = BotSlotByName(name);
	if (slot < 0)
		return;
	if (is_user_connected(g_iBot[slot]))
		server_cmd("kick #%d", get_user_userid(g_iBot[slot]));
	g_iBot[slot] = 0;
	g_bMove[slot] = false;
}

FreeSlot()
{
	for (new i = 0; i < MAX_BOTS; i++)
	{
		if (!g_iBot[i] || !is_user_connected(g_iBot[i]))
		{
			g_iBot[i] = 0;
			g_bMove[i] = false;
			return i;
		}
	}
	return -1;
}

BotSlotById(id)
{
	for (new i = 0; i < MAX_BOTS; i++)
	{
		if (g_iBot[i] == id)
			return i;
	}
	return -1;
}

BotSlotByName(const name[])
{
	for (new i = 0; i < MAX_BOTS; i++)
	{
		if (!g_iBot[i] || !is_user_connected(g_iBot[i]))
			continue;
		new current[32];
		get_user_name(g_iBot[i], current, charsmax(current));
		if (equali(current, name))
			return i;
	}
	return -1;
}
