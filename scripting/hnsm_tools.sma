#include <amxmodx>
#include <amxmisc>
#include <reapi>
#include <fun>
#include <engine>
#include <hnsm>

/* ============================================================================
 *  HNSM Maps - map list and per-map rules
 *
 *  configs/hnsm/maps.ini     one map per line:  mapname [category]
 *  configs/hnsm/maps/<map>.cfg
 *                            executed when a mix reaches the knife / wait / live
 *                            phase on that map. Use it for map specific rules,
 *                            e.g.  hnsm_roundtime 3   hnsm_t_flash 2   hnsm_t_smoke 0
 *
 *  /maps   prints the list (everybody); a watcher can pick a map from the menu
 *          to change the level while no mix is running.
 * ========================================================================== */

#include <amxmodx>
#include <amxmisc>
#include <hnsm>

#define PLUGIN_NAME     "HNSM Maps"
#define PLUGIN_AUTHOR   "HNSM"

#define MAX_MAPS        512
#define TASK_MAPCFG     7500
#define TASK_CHANGE     7501

new g_szMap[MAX_MAPS][32];
new g_szCat[MAX_MAPS][24];
new Float:g_flRound[MAX_MAPS];
new g_iFreeze[MAX_MAPS];
new g_iFlash[MAX_MAPS];
new g_iSmoke[MAX_MAPS];
new g_iCount;
new g_iMapMenuId;
new g_iMapMenuPage[MAX_PLAYERS + 1];

new Float:g_flDefRound[3] = {3.0, 2.5, 4.5};
new g_iDefFreeze[3] = {5, 5, 30};
new g_iDefFlash[3] = {1, 1, 2};
new g_iDefSmoke[3] = {1, 1, 1};

public hnsm_maps_init()
{
    register_dictionary("hnsm.txt");

    register_clcmd("say /maps",      "Cmd_Maps");
    register_clcmd("say_team /maps", "Cmd_Maps");
    g_iMapMenuId = register_menuid("HnsmMapMenu");
    register_menucmd(g_iMapMenuId, 1023, "MapMenuKey");

    LoadList();
}

LoadList()
{
    g_iCount = 0;
    new g_iSection, path[128], line[96];
    get_localinfo("amxx_configsdir", path, charsmax(path));
    format(path, charsmax(path), "%s/hnsm/maps.ini", path);

    new fp = fopen(path, "rt");
    if (!fp)
        return;

    while (!feof(fp) && g_iCount < MAX_MAPS)
    {
        fgets(fp, line, charsmax(line));
        trim(line);
        if (line[0] == EOS || line[0] == ';' || line[0] == '/' || line[0] == '#')
            continue;

        if (line[0] == '[')
        {
            new end = contain(line, "]");
            if (end > 1)
                line[end] = EOS;
            if (equali(line, "[skill"))
                g_iSection = 1;
            else if (equali(line, "[boost"))
                g_iSection = 2;
            else
                g_iSection = 0;
            continue;
        }

        new map[32], sRound[8], sFreeze[8], sFlash[8], sSmoke[8];
        parse(line, map, charsmax(map), sRound, charsmax(sRound), sFreeze, charsmax(sFreeze), sFlash, charsmax(sFlash), sSmoke, charsmax(sSmoke));
        if (!map[0] || map[0] == '[')
            continue;

        copy(g_szMap[g_iCount], charsmax(g_szMap[]), map);
        if (g_iSection == 1)
            copy(g_szCat[g_iCount], charsmax(g_szCat[]), "skill");
        else if (g_iSection == 2)
            copy(g_szCat[g_iCount], charsmax(g_szCat[]), "boost");
        else
            copy(g_szCat[g_iCount], charsmax(g_szCat[]), "default");

        g_flRound[g_iCount] = sRound[0] ? str_to_float(sRound) : g_flDefRound[g_iSection];
        g_iFreeze[g_iCount] = sFreeze[0] ? str_to_num(sFreeze) : g_iDefFreeze[g_iSection];
        g_iFlash[g_iCount] = sFlash[0] ? str_to_num(sFlash) : g_iDefFlash[g_iSection];
        g_iSmoke[g_iCount] = sSmoke[0] ? str_to_num(sSmoke) : g_iDefSmoke[g_iSection];
        g_iCount++;
    }
    fclose(fp);
    ApplyMapRules();
}

ApplyMapRules()
{
    new map[32], found = -1;
    get_mapname(map, charsmax(map));
    for (new i = 0; i < g_iCount; i++)
    {
        if (equali(g_szMap[i], map))
        {
            found = i;
            break;
        }
    }

    new Float:flRound = g_flDefRound[0];
    new freeze = g_iDefFreeze[0], flash = g_iDefFlash[0], smoke = g_iDefSmoke[0];
    if (found >= 0)
    {
        flRound = g_flRound[found];
        freeze = g_iFreeze[found];
        flash = g_iFlash[found];
        smoke = g_iSmoke[found];
    }
    set_cvar_float("hnsm_roundtime", flRound);
    if (hnsm_get_state() == HS_IDLE && hnsm_in_training()) {
        set_cvar_num("hns_timer", 0);
        set_cvar_num("mp_freezetime", 0);
    } else {
        set_cvar_num("hns_timer", freeze);
    }
    set_cvar_num("hns_hiders_flashbangs", flash);
    set_cvar_num("hns_hiders_smokegrenade", smoke);
}

// ============================================================ /maps
public Cmd_Maps(id)
{
    if (g_iCount == 0)
    {
        hnsm_say(id, "NO_MAPS");
        return PLUGIN_HANDLED;
    }

    console_print(id, "^n=== HNSM MAPS ===");
    for (new i = 0; i < g_iCount; i++)
        console_print(id, "%2d. %-28s %s", i + 1, g_szMap[i], g_szCat[i]);

    hnsm_say(id, "MAPS_CONSOLE", g_iCount);

    if (hnsm_is_watcher(id) && hnsm_get_state() == HS_IDLE)
        ShowMapMenu(id);

    return PLUGIN_HANDLED;
}

ShowMapMenu(id)
{
    if (!g_iCount)
        return;

    new pages = (g_iCount + 6) / 7;
    new p = g_iMapMenuPage[id];
    if (p < 0)
        p = 0;
    if (p >= pages)
        p = pages - 1;
    g_iMapMenuPage[id] = p;

    new buf[1024], text[96], n, keys = MENU_KEY_0;
    if (pages > 1)
        n = formatex(buf, charsmax(buf), "\r%L \w[%d/%d]^n", id, "TOOLS_MENU_TITLE", p + 1, pages);
    else
        n = formatex(buf, charsmax(buf), "\r%L^n", id, "TOOLS_MENU_TITLE");

    new start = p * 7;
    new pageItems = g_iCount - start;
    if (pageItems > 7)
        pageItems = 7;
    for (new k = 0; k < pageItems; k++)
    {
        new idx = start + k;
        if (g_szCat[idx][0])
            formatex(text, charsmax(text), "\r%d. \w%s \w[%s]^n", k + 1, g_szMap[idx], g_szCat[idx]);
        else
            formatex(text, charsmax(text), "\r%d. \w%s^n", k + 1, g_szMap[idx]);
        n += formatex(buf[n], charsmax(buf) - n, "%s", text);
        keys |= (1 << k);
        if ((k == 2 && pageItems > 3) || (k == 5 && pageItems > 6))
            n += formatex(buf[n], charsmax(buf) - n, "\w────────────^n");
    }

    if (pages > 1)
    {
        n += formatex(buf[n], charsmax(buf) - n, "\w────────────^n");
        if (p > 0)
        {
            n += formatex(buf[n], charsmax(buf) - n, "\r8. \w%L^n", id, "COMMON_PREV");
            keys |= MENU_KEY_8;
        }
        else
            n += formatex(buf[n], charsmax(buf) - n, "\w8. %L^n", id, "COMMON_PREV");
        if (p < pages - 1)
        {
            n += formatex(buf[n], charsmax(buf) - n, "\r9. \w%L^n", id, "COMMON_NEXT");
            keys |= MENU_KEY_9;
        }
        else
            n += formatex(buf[n], charsmax(buf) - n, "\w9. %L^n", id, "COMMON_NEXT");
    }
    n += formatex(buf[n], charsmax(buf) - n, "\w────────────^n");
    n += formatex(buf[n], charsmax(buf) - n, "\r0. \w%L^n", id, "COMMON_EXIT");
    show_menu(id, keys, buf, -1, "HnsmMapMenu");
}

public MapMenuKey(id, key)
{
    if (!is_user_connected(id))
        return PLUGIN_HANDLED;
    if (key == 9)
        return PLUGIN_HANDLED;
    if (!hnsm_is_watcher(id) || hnsm_get_state() != HS_IDLE)
        return PLUGIN_HANDLED;

    if (key == 7)
    {
        g_iMapMenuPage[id]--;
        ShowMapMenu(id);
        return PLUGIN_HANDLED;
    }
    if (key == 8)
    {
        g_iMapMenuPage[id]++;
        ShowMapMenu(id);
        return PLUGIN_HANDLED;
    }
    if (key < 0 || key > 6)
        return PLUGIN_HANDLED;

    new idx = g_iMapMenuPage[id] * 7 + key;
    if (idx < 0 || idx >= g_iCount)
        return PLUGIN_HANDLED;

    hnsm_say(0, "MAP_CHANGING", g_szMap[idx]);

    new data[1];
    data[0] = idx;
    remove_task(TASK_CHANGE);
    set_task(3.0, "Task_ChangeMap", TASK_CHANGE, data, sizeof data);
    return PLUGIN_HANDLED;
}

public Task_ChangeMap(data[])
{
    if (data[0] < 0 || data[0] >= g_iCount)
        return;
    if (hnsm_get_state() != HS_IDLE)
        return;
    server_cmd("changelevel %s", g_szMap[data[0]]);
}

// ============================================================ per-map rules
public hnsm_state_changed(old_state, new_state)
{
    if (old_state == HS_PAUSED)
        return;
    if (new_state == HS_KNIFE || new_state == HS_WAIT || new_state == HS_LIVE)
    {
        // run after the core has executed its own cfg, so map rules win
        remove_task(TASK_MAPCFG);
        set_task(0.3, "Task_MapCfg", TASK_MAPCFG, _, _, "", 0);
    }
}

public Task_MapCfg()
{
    new map[32], path[160];
    get_mapname(map, charsmax(map));
    get_localinfo("amxx_configsdir", path, charsmax(path));
    ApplyMapRules();
    format(path, charsmax(path), "%s/hnsm/maps/%s.cfg", path, map);

    if (!file_exists(path))
        return;

    server_cmd("exec addons/amxmodx/configs/hnsm/maps/%s.cfg", map);
    server_exec();

    // keep the client round clock equal to our timer after map rules changed it
    new st = hnsm_get_state();
    if (st == HS_WAIT || st == HS_LIVE)
        set_cvar_float("mp_roundtime", floatclamp(get_cvar_float("hnsm_roundtime"), 1.0, 9.0));
}
/* ============================================================================
 *  HNSM Tweaks - small extras taken from the public OpenHNS / GTR feature lists
 *
 *  - last hider supplies: when only one T is left alive in a live mix he gets
 *    extra grenades (hnsm_last_he / hnsm_last_flash / hnsm_last_smoke)
 *  - /showdmg   show the damage you deal (per player, default off)
 *  - /aa10 /aa100 /aa255  watcher: set sv_airaccelerate to 10 / 100 / 255
 *  - /specall /ttall /ctall  watcher: move every player (only while no mix runs)
 * ========================================================================== */

#include <amxmodx>
#include <amxmisc>
#include <reapi>
#include <fakemeta>
#include <hnsm>

#define PLUGIN_NAME     "HNSM Tweaks"
#define PLUGIN_AUTHOR   "HNSM"

new g_pLastHe, g_pLastFlash, g_pLastSmoke;
new g_pLastPub;

new bool:g_bShowDmg[MAX_PLAYERS + 1];
new bool:g_bLastGiven;
new TeamName:g_iPrevTeam[MAX_PLAYERS + 1];   // team before /np

public hnsm_tweaks_init()
{
    register_dictionary("hnsm.txt");

    g_pLastHe       = register_cvar("hnsm_last_he",      "0");
    g_pLastFlash    = register_cvar("hnsm_last_flash",   "1");
    g_pLastSmoke    = register_cvar("hnsm_last_smoke",   "1");
    g_pLastPub      = register_cvar("hnsm_last_pub",     "0");   // also in public rounds (no mix)

    register_clcmd("say /showdmg",      "Cmd_ShowDmg");
    register_clcmd("say_team /showdmg", "Cmd_ShowDmg");
    register_clcmd("say /aa10",         "Cmd_Aa10");
    register_clcmd("say /aa100",        "Cmd_Aa100");
    register_clcmd("say /aa255",        "Cmd_Aa255");
    register_clcmd("say /specall",      "Cmd_SpecAll");
    register_clcmd("say /ttall",        "Cmd_TtAll");
    register_clcmd("say /ctall",        "Cmd_CtAll");
    register_clcmd("say /bld",          "Cmd_Blend");
    register_clcmd("say /np",           "Cmd_NoPlay");
    register_clcmd("say /noplay",       "Cmd_NoPlay");
    register_clcmd("say /ip",           "Cmd_Play");
    register_clcmd("say /play",         "Cmd_Play");
    register_clcmd("say /blend",        "Cmd_Blend");

    RegisterHookChain(RG_CBasePlayer_Killed,     "RG_Killed_Post",   true);
    RegisterHookChain(RG_CBasePlayer_TakeDamage, "RG_Damage_Post",   true);
    RegisterHookChain(RG_CSGameRules_RestartRound, "RG_Restart_Post", true);
    register_forward(FM_EmitSound, "fwdEmitSoundPre", 0);
}

public fwdEmitSoundPre(id, iChannel, szSample[], Float:volume, Float:attenuation, fFlags, pitch)
{
    if (!is_user_alive(id) || get_member(id, m_iTeam) != TEAM_TERRORIST)
        return FMRES_IGNORED;
    if (!equal(szSample, "common/wpn_denyselect.wav"))
        return FMRES_IGNORED;

    emit_sound(id, iChannel, "buttons/blip1.wav", volume, attenuation, fFlags, pitch);
    return FMRES_SUPERCEDE;
}

public hnsm_tweaks_precache()
{
    precache_sound("buttons/bell1.wav");
    precache_sound("buttons/blip1.wav");
}

public hnsm_tweaks_client_connect(id)
{
    g_bShowDmg[id] = false;
    g_iPrevTeam[id] = TEAM_UNASSIGNED;
}

// ============================================================ last hider supplies
public RG_Restart_Post()
{
    g_bLastGiven = false;
}

public RG_Killed_Post(victim, killer, gib)
{
    if (g_bLastGiven)
        return;

    new st = hnsm_get_state();
    if (st != HS_LIVE && !(st == HS_IDLE && get_pcvar_num(g_pLastPub) && !get_cvar_num("hnsm_cur_dm")))
        return;

    if (get_member(victim, m_iTeam) != TEAM_TERRORIST)
        return;

    new alive = 0, last = 0;
    for (new i = 1; i <= MaxClients; i++)
    {
        if (is_user_alive(i) && get_member(i, m_iTeam) == TEAM_TERRORIST)
        {
            alive++;
            last = i;
        }
    }

    if (alive != 1)
        return;

    g_bLastGiven = true;

    GiveGrenades(last, "weapon_hegrenade",  get_pcvar_num(g_pLastHe));
    GiveGrenades(last, "weapon_flashbang",  get_pcvar_num(g_pLastFlash));
    GiveGrenades(last, "weapon_smokegrenade", get_pcvar_num(g_pLastSmoke));
    hnsm_say(last, "TW_LAST_T");
}

GiveGrenades(id, const item[], count)
{
    for (new i = 0; i < count; i++)
        rg_give_item(id, item);
}

// ============================================================ /showdmg
public Cmd_ShowDmg(id)
{
    g_bShowDmg[id] = !g_bShowDmg[id];
    hnsm_say(id, g_bShowDmg[id] ? "TW_DMG_ON" : "TW_DMG_OFF");
    return PLUGIN_HANDLED;
}

public RG_Damage_Post(victim, inflictor, attacker, Float:damage, damageBits)
{
    if (attacker < 1 || attacker > MaxClients || attacker == victim)
        return;

    if (!g_bShowDmg[attacker] || damage < 1.0)
        return;

    set_hudmessage(255, 120, 0, -1.0, 0.45, 0, 0.0, 0.8, 0.0, 0.1, 4);
    show_hudmessage(attacker, "-%d", floatround(damage));
}

// ============================================================ air acceleration
public Cmd_Aa10(id)  { SetAa(id, 10);  return PLUGIN_HANDLED; }
public Cmd_Aa100(id) { SetAa(id, 100); return PLUGIN_HANDLED; }
public Cmd_Aa255(id) { SetAa(id, 255); return PLUGIN_HANDLED; }

SetAa(id, value)
{
    if (!hnsm_is_watcher(id))
    {
        hnsm_say(id, "NO_ACCESS");
        return;
    }

    server_cmd("sv_airaccelerate %d", value);
    if (cvar_exists("kz_uq_airaccelerate"))
        set_cvar_num("kz_uq_airaccelerate", value);

    new szColor[4], iSender;
    if (value >= 200)
    {
        copy(szColor, charsmax(szColor), "^3");
        iSender = print_team_grey;
    }
    else if (value >= 50)
    {
        copy(szColor, charsmax(szColor), "^3");
        iSender = print_team_red;
    }
    else
    {
        copy(szColor, charsmax(szColor), "^1");
        iSender = print_team_default;
    }

    new fmt[256], msg[320];
    for (new i = 1; i <= MaxClients; i++)
    {
        if (!is_user_connected(i) || is_user_bot(i))
            continue;
        if (!LookupLangKey(fmt, charsmax(fmt), "TW_AA", i))
            copy(fmt, charsmax(fmt), "TW_AA");
        formatex(msg, charsmax(msg), fmt, szColor, value);
        client_print_color(i, iSender, "%s %s", HNSM_PREFIX, msg);
    }
}

// ============================================================ move everybody
stock TwSetSpec(id)
{
    if (id < 1 || id > MaxClients || !is_user_connected(id) || is_user_connecting(id) || is_user_hltv(id))
        return;
    if (is_user_alive(id))
        user_silentkill(id);
    if (get_member(id, m_iTeam) != TEAM_SPECTATOR)
        rg_set_user_team(id, TEAM_SPECTATOR);
    set_entvar(id, var_effects, get_entvar(id, var_effects) | EF_NODRAW);
    set_entvar(id, var_movetype, MOVETYPE_NOCLIP);
    set_entvar(id, var_solid, SOLID_NOT);
    set_entvar(id, var_deadflag, DEAD_DEAD);
    set_entvar(id, var_takedamage, DAMAGE_NO);
    set_entvar(id, var_iuser1, OBS_ROAMING);
    set_entvar(id, var_iuser2, 0);
    set_pev(id, pev_flags, pev(id, pev_flags) & ~FL_FROZEN);
    set_member(id, m_iJoiningState, JOINED);
    set_member(id, m_afPhysicsFlags, get_member(id, m_afPhysicsFlags) | PFLAG_OBSERVER);
    set_member(id, m_iHideHUD, get_member(id, m_iHideHUD) | HIDEHUD_WEAPONS | HIDEHUD_HEALTH);
    rg_set_observer_mode(id, OBS_ROAMING);
    client_cmd(id, "spec_mode 4");
}

stock TwSetTeam(id, TeamName:team)
{
    if (id < 1 || id > MaxClients || !is_user_connected(id) || is_user_connecting(id) || is_user_hltv(id))
        return;
    if (team != TEAM_TERRORIST && team != TEAM_CT)
        return;
    new bool:was_alive = bool:is_user_alive(id);
    set_entvar(id, var_iuser1, 0);
    set_entvar(id, var_iuser2, 0);
    set_member(id, m_afPhysicsFlags, get_member(id, m_afPhysicsFlags) & ~PFLAG_OBSERVER);
    set_entvar(id, var_effects, 0);
    set_entvar(id, var_movetype, MOVETYPE_WALK);
    set_entvar(id, var_solid, SOLID_SLIDEBOX);
    set_entvar(id, var_deadflag, DEAD_NO);
    set_entvar(id, var_takedamage, DAMAGE_AIM);
    set_member(id, m_iJoiningState, JOINED);
    set_member(id, m_iHideHUD, get_member(id, m_iHideHUD) & ~(HIDEHUD_WEAPONS | HIDEHUD_HEALTH));
    if (get_member(id, m_iTeam) != team)
        rg_set_user_team(id, team);
    set_pev(id, pev_flags, pev(id, pev_flags) & ~FL_FROZEN);
    if (!was_alive)
        spawn(id);
    else
        rg_round_respawn(id);
    if (!is_user_alive(id))
        spawn(id);
    set_entvar(id, var_iuser1, 0);
    set_entvar(id, var_iuser2, 0);
    set_member(id, m_afPhysicsFlags, get_member(id, m_afPhysicsFlags) & ~PFLAG_OBSERVER);
    set_member(id, m_iHideHUD, get_member(id, m_iHideHUD) & ~(HIDEHUD_WEAPONS | HIDEHUD_HEALTH));
    set_view(id, CAMERA_NONE);
}

public Cmd_SpecAll(id) { MoveAll(id, TEAM_SPECTATOR); return PLUGIN_HANDLED; }
public Cmd_TtAll(id)   { MoveAll(id, TEAM_TERRORIST); return PLUGIN_HANDLED; }
public Cmd_CtAll(id)   { MoveAll(id, TEAM_CT);        return PLUGIN_HANDLED; }

MoveAll(id, TeamName:team)
{
    if (!hnsm_is_watcher(id))
    {
        hnsm_say(id, "NO_ACCESS");
        return;
    }

    if (hnsm_get_state() != HS_IDLE)
    {
        hnsm_say(id, "CANT_NOW");
        return;
    }

    for (new i = 1; i <= MaxClients; i++)
    {
        if (!is_user_connected(i) || is_user_hltv(i))
            continue;

        if (team == TEAM_SPECTATOR)
            TwSetSpec(i);
        else
            TwSetTeam(i, team);
    }

    hnsm_say(0, "TW_MOVED");
}

// /np - step out to spectators, /ip - come back to the team you had
public Cmd_NoPlay(id)
{
    if (hnsm_get_state() != HS_IDLE || hnsm_get_team(id) != HT_NONE)
    {
        hnsm_say(id, "CANT_NOW");
        return PLUGIN_HANDLED;
    }

    new TeamName:t = get_member(id, m_iTeam);
    if (t != TEAM_TERRORIST && t != TEAM_CT)
        return PLUGIN_HANDLED;

    g_iPrevTeam[id] = t;
    TwSetSpec(id);
    hnsm_say(id, "TW_NP");
    return PLUGIN_HANDLED;
}

public Cmd_Play(id)
{
    if (hnsm_get_state() != HS_IDLE)
    {
        hnsm_say(id, "CANT_NOW");
        return PLUGIN_HANDLED;
    }

    if (get_member(id, m_iTeam) != TEAM_SPECTATOR)
        return PLUGIN_HANDLED;

    new TeamName:t = g_iPrevTeam[id];
    if (t != TEAM_TERRORIST && t != TEAM_CT)
        t = TEAM_CT;

    TwSetTeam(id, t);
    hnsm_say(id, "TW_IP");
    return PLUGIN_HANDLED;
}

// /bld - shuffle everybody who is on a team into two even teams
public Cmd_Blend(id)
{
    if (!hnsm_is_watcher(id))
    {
        hnsm_say(id, "NO_ACCESS");
        return PLUGIN_HANDLED;
    }

    if (hnsm_get_state() != HS_IDLE)
    {
        hnsm_say(id, "CANT_NOW");
        return PLUGIN_HANDLED;
    }

    new ids[MAX_PLAYERS], n = 0;
    for (new i = 1; i <= MaxClients; i++)
    {
        if (!is_user_connected(i) || is_user_hltv(i))
            continue;

        new TeamName:t = get_member(i, m_iTeam);
        if (t == TEAM_TERRORIST || t == TEAM_CT)
            ids[n++] = i;
    }

    // Fisher-Yates shuffle
    for (new i = n - 1; i > 0; i--)
    {
        new j = random_num(0, i);
        new tmp = ids[i];
        ids[i] = ids[j];
        ids[j] = tmp;
    }

    for (new i = 0; i < n; i++)
        rg_set_user_team(ids[i], (i % 2) ? TEAM_CT : TEAM_TERRORIST);

    hnsm_say(0, "TW_BLEND");
    return PLUGIN_HANDLED;
}

/* ============================================================================
 *  HNSM Extras - small quality-of-life announcements
 *   - remaining-time warnings (60 / 30 / 10 s) during a live round
 *   - match point / tied-at-point notice at the start of a round
 *   - round result line with how long the hiders survived
 *   - short sounds for round end and match end (hnsm_sounds 0 disables)
 * ========================================================================== */

#include <amxmodx>
#include <reapi>
#include <hnsm>

new g_pSounds, g_pRoundTime;
new bool:g_bWarned[3];

public hnsm_extras_init()
{
    register_dictionary("hnsm.txt");

    g_pSounds    = register_cvar("hnsm_sounds", "1");
    g_pRoundTime = get_cvar_pointer("hnsm_roundtime");

    set_task(1.0, "Task_Tick", 0, _, _, "b");
}

PlaySound(const snd[])
{
    if (!get_pcvar_num(g_pSounds))
        return;
    client_cmd(0, "spk ^"%s^"", snd);
}

public hnsm_round_start(round, t_team)
{
    g_bWarned[0] = g_bWarned[1] = g_bWarned[2] = false;

    new need = hnsm_get_winscore();
    new a = hnsm_get_score(HT_A), b = hnsm_get_score(HT_B);

    if (a == need - 1 && b == need - 1)
        hnsm_say(0, "EX_DECIDER");
    else if (a == need - 1 || b == need - 1)
    {
        new name[32];
        hnsm_get_team_name(a > b ? HT_A : HT_B, name, charsmax(name));
        hnsm_say(0, "EX_MATCHPOINT", name);
    }
}

public Task_Tick()
{
    if (hnsm_get_state() != HS_LIVE || !g_pRoundTime)
        return;

    new total = floatround(get_pcvar_float(g_pRoundTime) * 60.0);
    new left  = total - hnsm_get_round_time();

    new idx = -1;
    if (left <= 10 && left > 0)       idx = 2;
    else if (left <= 30 && left > 10) idx = 1;
    else if (left <= 60 && left > 30) idx = 0;

    if (idx < 0 || g_bWarned[idx])
        return;

    g_bWarned[idx] = true;
    // only announce the threshold we are actually crossing
    hnsm_say(0, "EX_TIMELEFT", idx == 0 ? 60 : (idx == 1 ? 30 : 10));
    if (idx == 2)
        PlaySound("fvox/blip.wav");
}

public hnsm_round_end(round, winner_team, bool:t_won, elapsed)
{
    if (winner_team == HT_NONE)
        return;

    new name[32], m[16];
    hnsm_get_team_name(winner_team, name, charsmax(name));
    hnsm_fmt_time(elapsed, m, charsmax(m));
    hnsm_say(0, "EX_ROUNDRESULT", name, t_won ? "T" : "CT", m);
    PlaySound("buttons/bell1.wav");
}

public hnsm_match_end(winner_team, bool:surrender)
{
    PlaySound("ambience/xtal_down1.wav");
}

public plugin_init()
{
    register_plugin("HNSM Tools", HNSM_VERSION, "HNSM");
    hnsm_maps_init();
    hnsm_tweaks_init();
    hnsm_extras_init();
}

public plugin_precache()
{
    hnsm_tweaks_precache();
}

public plugin_cfg()
{
    new file[128];
    get_configsdir(file, charsmax(file));
    format(file, charsmax(file), "%s/hnsm/tweaks.cfg", file);
    if (file_exists(file))
        server_cmd("exec %s", file);
    ApplyMapRules();
}

public client_connect(id)
{
    hnsm_tweaks_client_connect(id);
}
