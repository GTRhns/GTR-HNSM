#include <amxmodx>
#include <amxmisc>
#include <fakemeta>
#include <reapi>
#include <hnsm>

/* ============================================================================
 *  HNSM Semiclip
 *
 *  Teammate-only pass-through, adapted from the main servers' team-semiclip
 *  (ReAPI RH_SV_AllowPhysent hook + FM_AddToFullPack solid hide). The main
 *  servers do NOT load the resemiclip metamod module in meta list; the
 *  compiled team-semiclip 2.2 plugin does the work through ReAPI.
 *
 *  hnsm_semiclip 0 = off (default), 1 = auto, 2 = force on
 *  auto: live mix (HS_LIVE) on for [skill] maps only; training/warmup/public
 *        (HS_IDLE) stays off. Force on (2) must be picked manually by admin.
 * ========================================================================== */

#define PLUGIN_NAME     "HNSM Semiclip"
#define PLUGIN_VERSION  "1.0.0"
#define PLUGIN_AUTHOR   "HNSM"

new g_pSemiclip;
new g_iMapType;                      // 0 default, 1 skill, 2 boost
new bool:g_bActive;
new HookChain:g_hAllowPhysent;

public plugin_init()
{
	register_plugin(PLUGIN_NAME, PLUGIN_VERSION, PLUGIN_AUTHOR);

	g_pSemiclip = register_cvar("hnsm_semiclip", "0");   // 0 off, 1 auto, 2 force on

	g_hAllowPhysent = RegisterHookChain(RH_SV_AllowPhysent, "OnAllowPhysent", false);
	if (g_hAllowPhysent != INVALID_HOOKCHAIN)
		DisableHookChain(g_hAllowPhysent);

	register_forward(FM_AddToFullPack, "fwdAddToFullPack_Post", 1);
	RegisterHookChain(RG_CSGameRules_RestartRound, "OnRoundRestart", true);

	set_task(0.5, "Task_Tick", 52110, _, _, "b");
}

public plugin_cfg()
{
	LoadMapType();
	ApplyState();
}

public hnsm_state_changed(old_state, new_state)
{
	if (old_state != new_state)
		ApplyState();
}

public OnRoundRestart()
{
	ApplyState();
	return HC_CONTINUE;
}

public Task_Tick()
{
	ApplyState();
}

bool:ShouldEnable()
{
	new mode = get_pcvar_num(g_pSemiclip);
	if (mode <= 0)
		return false;
	if (mode >= 2)
		return true;

	new st = hnsm_get_state();
	if (st == HS_LIVE)
		return g_iMapType == 1;      // live mix: skill maps only
	return false;                    // training / warmup / public: off by default
}

ApplyState()
{
	new bool:want = ShouldEnable();
	if (want == g_bActive)
		return;

	g_bActive = want;
	if (g_hAllowPhysent == INVALID_HOOKCHAIN)
		return;
	if (g_bActive)
		EnableHookChain(g_hAllowPhysent);
	else
		DisableHookChain(g_hAllowPhysent);
}

public OnAllowPhysent(ent, client)
{
	if (!g_bActive)
		return HC_CONTINUE;
	if (ent < 1 || ent > MaxClients || client < 1 || client > MaxClients)
		return HC_CONTINUE;
	if (ent == client)
		return HC_CONTINUE;
	if (!is_user_alive(ent) || !is_user_alive(client))
		return HC_CONTINUE;
	if (get_member(ent, m_iTeam) != get_member(client, m_iTeam))
		return HC_CONTINUE;

	SetHookChainReturn(ATYPE_BOOL, false);
	return HC_SUPERCEDE;
}

public fwdAddToFullPack_Post(es_handle, e, ent, host, hostflags, player, pset)
{
	if (!g_bActive || !player)
		return FMRES_IGNORED;
	if (ent < 1 || ent > MaxClients || host < 1 || host > MaxClients)
		return FMRES_IGNORED;
	if (ent == host)
		return FMRES_IGNORED;
	if (!is_user_alive(ent) || !is_user_alive(host))
		return FMRES_IGNORED;
	if (get_member(ent, m_iTeam) != get_member(host, m_iTeam))
		return FMRES_IGNORED;

	set_es(es_handle, ES_Solid, SOLID_NOT);
	return FMRES_IGNORED;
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
