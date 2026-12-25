#include <amxmodx>
#include <reapi>
#include <fakemeta>
#include <hnsm>

#define PLUGIN_NAME     "HNSM Spawn"
#define PLUGIN_AUTHOR   "HNSM"

new g_iCountSpawns
new Float:g_flSpawnsOrigin[32][3]
new g_iCurrentSpawn[MAX_PLAYERS + 1]
new g_pSpawnCt

new Float:g_flSize[][3] =
{
	{0.0, 0.0, 1.0}, {0.0, 0.0, -1.0}, {0.0, 1.0, 0.0}, {0.0, -1.0, 0.0}, {1.0, 0.0, 0.0}, {-1.0, 0.0, 0.0}, {-1.0, 1.0, 1.0}, {1.0, 1.0, 1.0}, {1.0, -1.0, 1.0}, {1.0, 1.0, -1.0}, {-1.0, -1.0, 1.0}, {1.0, -1.0, -1.0}, {-1.0, 1.0, -1.0}, {-1.0, -1.0, -1.0},
	{0.0, 0.0, 2.0}, {0.0, 0.0, -2.0}, {0.0, 2.0, 0.0}, {0.0, -2.0, 0.0}, {2.0, 0.0, 0.0}, {-2.0, 0.0, 0.0}, {-2.0, 2.0, 2.0}, {2.0, 2.0, 2.0}, {2.0, -2.0, 2.0}, {2.0, 2.0, -2.0}, {-2.0, -2.0, 2.0}, {2.0, -2.0, -2.0}, {-2.0, 2.0, -2.0}, {-2.0, -2.0, -2.0}
}

public plugin_init()
{
	register_plugin(PLUGIN_NAME, HNSM_VERSION, PLUGIN_AUTHOR)
	register_dictionary("hnsm.txt")
	g_pSpawnCt = register_cvar("hnsm_spawnct", "1")

	static iEntity
	while (g_iCountSpawns < sizeof(g_flSpawnsOrigin) && (iEntity = rg_find_ent_by_class(iEntity, "info_player_start")))
	{
		get_entvar(iEntity, var_origin, g_flSpawnsOrigin[g_iCountSpawns])
		g_iCountSpawns++
	}

	RegisterHookChain(RG_CBasePlayer_UseEmpty, "CBasePlayer_UseEmpty", true)
	RegisterHookChain(RG_CBasePlayer_Spawn, "CBasePlayer_Spawn", true)
}

public CBasePlayer_UseEmpty(const pPlayer)
{
	if (!get_pcvar_num(g_pSpawnCt) || g_iCountSpawns <= 0)
		return

	if (!IsSpawnSelectable(pPlayer) || get_member(pPlayer, m_iTeam) != TEAM_CT || !is_user_alive(pPlayer))
		return

	if (++g_iCurrentSpawn[pPlayer] >= g_iCountSpawns)
		g_iCurrentSpawn[pPlayer] = 0

	set_entvar(pPlayer, var_origin, g_flSpawnsOrigin[g_iCurrentSpawn[pPlayer]])

	for (new iDHUD = 0; iDHUD < 8; iDHUD++)
		show_dhudmessage(pPlayer, "")

	new szFmt[96], szMsg[128]
	if (!LookupLangKey(szFmt, charsmax(szFmt), "SPAWN_CT_SELECT", pPlayer))
		copy(szFmt, charsmax(szFmt), "Spawn point [#%d]")
	formatex(szMsg, charsmax(szMsg), szFmt, g_iCurrentSpawn[pPlayer] + 1)

	set_dhudmessage(100, 100, 100, -1.0, 0.899999, 0, 0.0, 1.6, 0.0, 0.2)
	show_dhudmessage(pPlayer, "%s", szMsg)

	checkForStuck(pPlayer)
}

/* HNSM uses hns_timer for the hiding phase: FakeFrame keeps CT frozen with
 * FL_FROZEN while the timer runs (mp_freezetime is 0 in live matches).
 * Public/warmup keeps the engine freeze period. */
stock bool:IsSpawnSelectable(const pPlayer)
{
	if (get_member_game(m_bFreezePeriod))
		return true

	return bool:(get_entvar(pPlayer, var_flags) & FL_FROZEN)
}

public checkForStuck(const pPlayer)
{
	static iHull
	static Float:flOrigin[3]
	static Float:flMins[3]
	static Float:flVector[3]

	get_entvar(pPlayer, var_origin, flOrigin)

	iHull = (get_entvar(pPlayer, var_flags) & FL_DUCKING) ? HULL_HEAD : HULL_HUMAN

	if (isHullVacant(flOrigin, iHull, pPlayer) || get_entvar(pPlayer, var_movetype) == MOVETYPE_NOCLIP || get_entvar(pPlayer, var_solid) == SOLID_NOT)
		return

	get_entvar(pPlayer, var_mins, flMins)

	for (new i = 0; i < sizeof(g_flSize); i++)
	{
		for (new j = 0; j < 3; j++)
			flVector[j] = flOrigin[j] - flMins[j] * g_flSize[i][j]

		if (isHullVacant(flVector, iHull, pPlayer))
		{
			set_entvar(pPlayer, var_origin, flVector)
			set_entvar(pPlayer, var_velocity, Float:{0.0, 0.0, 0.0})
			break
		}
	}
}

stock bool:isHullVacant(const Float:flOrigin[3], const iHull, const pPlayer)
{
	static iTraceResult
	engfunc(EngFunc_TraceHull, flOrigin, flOrigin, 0, iHull, pPlayer, iTraceResult)

	return !get_tr2(iTraceResult, TR_StartSolid) && !get_tr2(iTraceResult, TR_AllSolid) && get_tr2(iTraceResult, TR_InOpen)
}

public CBasePlayer_Spawn(const pPlayer)
{
	g_iCurrentSpawn[pPlayer] = 0
}
