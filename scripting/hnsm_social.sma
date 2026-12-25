#include <amxmodx>
#include <amxmisc>
#include <reapi>
#include <hnsm>

/* ============================================================================
 *  HNSM Chat - chat and voice manager for mixes
 *
 *  While a mix is running (not in IDLE):
 *    - spectators only talk to spectators and watchers (no leaking of info)
 *    - dead players only talk to dead players / spectators during a live round
 *    - team chat (say_team) reaches only the own team
 *    - messages get the team tag and [W] for watchers
 *    - voice follows the same rules (hnsm_voice_team 1: match players hear only their team)
 *  A simple flood protection is active all the time.
 * ========================================================================== */

#include <amxmodx>
#include <amxmisc>
#include <fun>
#include <reapi>
#include <hnsm>

native bool:hnsm_voice_blocked(listener, sender);

#define PLUGIN_NAME     "HNSM Chat"
#define PLUGIN_AUTHOR   "HNSM"

new Float:g_flLastMsg[MAX_PLAYERS + 1];
new g_pFlood, g_pVoiceTeam;

public hnsm_chat_init()
{
    register_dictionary("hnsm.txt");

    g_pFlood     = register_cvar("hnsm_chat_flood", "0.7");   // seconds between two messages, 0 = off
    g_pVoiceTeam = register_cvar("hnsm_voice_team", "0");

    register_clcmd("say",      "Cmd_Say");
    register_clcmd("say_team", "Cmd_SayTeam");

    RegisterHookChain(RG_CSGameRules_CanPlayerHearPlayer, "RG_CanHear_Pre", false);
}

public Cmd_Say(id)     { return HandleChat(id, false); }
public Cmd_SayTeam(id) { return HandleChat(id, true); }

HandleChat(id, bool:teamChat)
{
    static msg[192];
    read_args(msg, charsmax(msg));
    remove_quotes(msg);
    trim(msg);

    if (msg[0] == EOS)
        return PLUGIN_HANDLED;

    // plugin commands are handled by their own registrations
    if (msg[0] == '/' || msg[0] == '!')
        return PLUGIN_CONTINUE;

    new Float:flood = get_pcvar_float(g_pFlood);
    new Float:now = get_gametime();
    if (flood > 0.0 && now - g_flLastMsg[id] < flood)
    {
        hnsm_say(id, "CHAT_FLOOD");
        return PLUGIN_HANDLED;
    }
    g_flLastMsg[id] = now;

    // outside of a mix the normal game chat is used
    if (hnsm_get_state() == HS_IDLE)
        return PLUGIN_CONTINUE;

    new team = hnsm_get_team(id);
    new bool:alive = bool:is_user_alive(id);

    new prefix[96], tname[32];
    prefix[0] = EOS;

    if (team == HT_NONE)
        add(prefix, charsmax(prefix), "(Spec) ");
    else if (!alive)
        add(prefix, charsmax(prefix), "*DEAD* ");

    if (hnsm_is_watcher(id))
        add(prefix, charsmax(prefix), "^4[W]^1 ");

    if (team != HT_NONE)
    {
        hnsm_get_team_name(team, tname, charsmax(tname));
        format(prefix, charsmax(prefix), "%s^1[%s] ", prefix, tname);
    }

    if (teamChat)
        add(prefix, charsmax(prefix), "(Team) ");

    for (new i = 1; i <= MaxClients; i++)
    {
        if (!is_user_connected(i) || is_user_bot(i))
            continue;
        if (!CanSee(i, id, teamChat))
            continue;
        client_print_color(i, id, "%s^3%n^1 : %s", prefix, id, msg);
    }

    server_print("[HNSM chat] %n: %s", id, msg);
    return PLUGIN_HANDLED;
}

bool:CanSee(listener, sender, bool:teamChat)
{
    if (listener == sender || hnsm_is_watcher(listener))
        return true;

    new lteam = hnsm_get_team(listener);
    new steam = hnsm_get_team(sender);

    // spectators talk among themselves
    if (steam == HT_NONE)
        return (lteam == HT_NONE);

    // a dead player must not give information to the living during the round
    if (hnsm_get_state() == HS_LIVE && !is_user_alive(sender) && lteam != HT_NONE && is_user_alive(listener))
        return false;

    if (teamChat)
        return (lteam == steam);

    return true;
}

// ============================================================ voice
public RG_CanHear_Pre(listener, sender)
{
    if (listener >= 1 && listener <= MaxClients && sender >= 1 && sender <= MaxClients
        && listener != sender && hnsm_voice_blocked(listener, sender))
    {
        SetHookChainReturn(ATYPE_BOOL, false);
        return HC_SUPERCEDE;
    }

    if (hnsm_get_state() == HS_IDLE)
        return HC_CONTINUE;

    new lteam = hnsm_get_team(listener);
    new steam = hnsm_get_team(sender);
    new bool:hear = true;

    if (steam == HT_NONE)
        hear = (lteam == HT_NONE) || hnsm_is_watcher(listener);
    else if (hnsm_get_state() == HS_LIVE && !is_user_alive(sender) && lteam != HT_NONE && is_user_alive(listener))
        hear = false;
    else if (get_pcvar_num(g_pVoiceTeam) && lteam != HT_NONE)
        hear = (lteam == steam);

    if (hear)
    {
        if (lteam != HT_NONE && steam != HT_NONE)
        {
            SetHookChainReturn(ATYPE_BOOL, true);
            return HC_SUPERCEDE;
        }
        return HC_CONTINUE;
    }

    SetHookChainReturn(ATYPE_BOOL, false);
    return HC_SUPERCEDE;
}

public hnsm_chat_client_disconnected(id)
{
    g_flLastMsg[id] = 0.0;
}
/* ============================================================================
 *  HNSM Info - /rules /hnsquery (spectator HUDs are handled by specinfo)
 * ========================================================================== */

#include <amxmodx>
#include <amxmisc>
#include <reapi>
#include <hnsm>

#define PLUGIN_NAME     "HNSM Info"
#define PLUGIN_AUTHOR   "HNSM"

public hnsm_info_init()
{
    register_dictionary("hnsm.txt");

    register_clcmd("say /rules",         "Cmd_Rules");
    register_clcmd("say_team /rules",    "Cmd_Rules");
    register_clcmd("say /hnsquery",      "Cmd_Query");
    register_clcmd("say_team /hnsquery", "Cmd_Query");
}

public hnsm_info_client_putinserver(id)
{
    #pragma unused id
}

// /hnsquery - where the current mix stands
public Cmd_Query(id)
{
    new st = hnsm_get_state();
    if (st == HS_IDLE)
    {
        hnsm_say(id, "Q_IDLE");
        return PLUGIN_HANDLED;
    }

    new nameA[32], nameB[32], tm[16];
    hnsm_get_team_name(HT_A, nameA, charsmax(nameA));
    hnsm_get_team_name(HT_B, nameB, charsmax(nameB));
    hnsm_fmt_time(hnsm_get_round_time(), tm, charsmax(tm));

    hnsm_say(id, "Q_LINE", nameA, hnsm_get_score(HT_A), nameB, hnsm_get_score(HT_B), hnsm_get_round(), hnsm_get_winscore(), tm);
    return PLUGIN_HANDLED;
}

// /rules - how a mix is played
public Cmd_Rules(id)
{
    hnsm_say(id, "RULES_HEAD");
    hnsm_say(id, "RULES_1", hnsm_get_winscore());
    hnsm_say(id, "RULES_2", get_cvar_float("hnsm_roundtime"));
    hnsm_say(id, "RULES_3");
    hnsm_say(id, "RULES_4");
    return PLUGIN_HANDLED;
}
/* ============================================================================
 *  HNSM Recontrol - hand your place in the match over to somebody else
 *
 *  /recontrol  (/rc)   a match player picks a spectator; the spectator gets a
 *                      yes/no question. On "yes" he takes the place (team and
 *                      side) and the old player becomes spectator.
 *  Only while the match is waiting, live or paused.
 * ========================================================================== */

#include <amxmodx>
#include <amxmisc>
#include <reapi>
#include <hnsm>

#define PLUGIN_NAME     "HNSM Recontrol"
#define PLUGIN_AUTHOR   "HNSM"

#define TASK_ASK        7800
#define COOLDOWN        30.0
#define RC_SCREEN_PICK  0
#define RC_SCREEN_ASK   1

new g_iFrom;                    // player who gives his place away
new g_iTo;                      // candidate
new Float:g_flLast[MAX_PLAYERS + 1];
new g_iRcMenuId;
new g_iRcScreen[MAX_PLAYERS + 1];
new g_iRcPage[MAX_PLAYERS + 1];

public hnsm_recontrol_init()
{
    register_dictionary("hnsm.txt");

    register_clcmd("say /recontrol",      "Cmd_Recontrol");
    register_clcmd("say_team /recontrol", "Cmd_Recontrol");
    register_clcmd("say /rc",             "Cmd_Recontrol");
    register_clcmd("say_team /rc",        "Cmd_Recontrol");
    g_iRcMenuId = register_menuid("HnsmRecontrolMenu");
    register_menucmd(g_iRcMenuId, 1023, "RcMenuKey");
}

FillRcCandidates(ids[], max)
{
    new n = 0;
    for (new i = 1; i <= MaxClients && n < max; i++)
    {
        if (!is_user_connected(i) || is_user_connecting(i) || is_user_hltv(i) || is_user_bot(i))
            continue;
        if (hnsm_get_team(i) != HT_NONE || hnsm_is_banned(i))
            continue;
        ids[n++] = i;
    }
    return n;
}

public Cmd_Recontrol(id)
{
    new st = hnsm_get_state();
    if ((st != HS_WAIT && st != HS_LIVE && st != HS_PAUSED) || hnsm_get_team(id) == HT_NONE)
    {
        hnsm_say(id, "CANT_NOW");
        return PLUGIN_HANDLED;
    }

    if (g_iFrom)
    {
        hnsm_say(id, "RC_BUSY");
        return PLUGIN_HANDLED;
    }

    if (get_gametime() - g_flLast[id] < COOLDOWN)
    {
        hnsm_say(id, "RC_COOLDOWN");
        return PLUGIN_HANDLED;
    }

    g_iRcScreen[id] = RC_SCREEN_PICK;
    g_iRcPage[id] = 0;
    ShowRcPickMenu(id);
    return PLUGIN_HANDLED;
}

ShowRcPickMenu(id)
{
    new ids[33], count = FillRcCandidates(ids, charsmax(ids));
    if (!count)
    {
        hnsm_say(id, "NO_SUBS");
        return;
    }

    new pages = (count + 6) / 7;
    new p = g_iRcPage[id];
    if (p < 0)
        p = 0;
    if (p >= pages)
        p = pages - 1;
    g_iRcPage[id] = p;

    new buf[1024], name[32], n, keys = MENU_KEY_0;
    if (pages > 1)
        n = formatex(buf, charsmax(buf), "\r%L \w[%d/%d]^n", id, "RC_MENU_TITLE", p + 1, pages);
    else
        n = formatex(buf, charsmax(buf), "\r%L^n", id, "RC_MENU_TITLE");

    new start = p * 7;
    new pageItems = count - start;
    if (pageItems > 7)
        pageItems = 7;
    for (new k = 0; k < pageItems; k++)
    {
        get_user_name(ids[start + k], name, charsmax(name));
        n += formatex(buf[n], charsmax(buf) - n, "\r%d. \w%s^n", k + 1, name);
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
    show_menu(id, keys, buf, -1, "HnsmRecontrolMenu");
}

ShowRcAskMenu(target, const name[], const tname[])
{
    static buf[512];
    new n = formatex(buf, charsmax(buf), "\r%L^n", target, "RC_MENU_TITLE");
    n += formatex(buf[n], charsmax(buf) - n, "\w%L \y[%s]^n", target, "RC_ASK_TEXT", name, tname);
    n += formatex(buf[n], charsmax(buf) - n, "\w────────────^n");
    n += formatex(buf[n], charsmax(buf) - n, "\r1. \y%L^n", target, "RC_ACCEPT");
    n += formatex(buf[n], charsmax(buf) - n, "\r2. \w%L^n", target, "RC_DECLINE");
    n += formatex(buf[n], charsmax(buf) - n, "\w────────────^n");
    n += formatex(buf[n], charsmax(buf) - n, "\r0. \w%L^n", target, "COMMON_CLOSE");
    g_iRcScreen[target] = RC_SCREEN_ASK;
    show_menu(target, MENU_KEY_1|MENU_KEY_2|MENU_KEY_0, buf, -1, "HnsmRecontrolMenu");
}

public RcMenuKey(id, key)
{
    if (!is_user_connected(id))
        return PLUGIN_HANDLED;
    if (g_iRcScreen[id] == RC_SCREEN_ASK)
    {
        RcAskKey(id, key);
        return PLUGIN_HANDLED;
    }

    if (key == 9)
        return PLUGIN_HANDLED;

    new st = hnsm_get_state();
    if ((st != HS_WAIT && st != HS_LIVE && st != HS_PAUSED) || hnsm_get_team(id) == HT_NONE)
        return PLUGIN_HANDLED;

    if (key == 7)
    {
        g_iRcPage[id]--;
        ShowRcPickMenu(id);
        return PLUGIN_HANDLED;
    }
    if (key == 8)
    {
        g_iRcPage[id]++;
        ShowRcPickMenu(id);
        return PLUGIN_HANDLED;
    }
    if (key < 0 || key > 6)
        return PLUGIN_HANDLED;
    if (g_iFrom)
    {
        hnsm_say(id, "RC_BUSY");
        return PLUGIN_HANDLED;
    }

    new ids[33], count = FillRcCandidates(ids, charsmax(ids));
    new idx = g_iRcPage[id] * 7 + key;
    if (idx < 0 || idx >= count)
        return PLUGIN_HANDLED;
    new target = ids[idx];
    if (!is_user_connected(target) || hnsm_get_team(target) != HT_NONE)
        return PLUGIN_HANDLED;

    g_iFrom = id;
    g_iTo = target;
    g_flLast[id] = get_gametime();

    new name[32], tname[32];
    get_user_name(id, name, charsmax(name));
    hnsm_get_team_name(hnsm_get_team(id), tname, charsmax(tname));
    ShowRcAskMenu(target, name, tname);

    hnsm_say(id, "RC_ASKED");

    remove_task(TASK_ASK);
    set_task(15.0, "Task_AskTimeout", TASK_ASK);
    return PLUGIN_HANDLED;
}

RcAskKey(id, key)
{
    if (id != g_iTo)
        return;
    if (key != 0 && key != 1 && key != 9)
        return;
    remove_task(TASK_ASK);

    new from = g_iFrom, to = g_iTo;
    g_iFrom = g_iTo = 0;
    g_iRcScreen[id] = RC_SCREEN_PICK;
    g_iRcPage[id] = 0;

    if (key != 0 || !is_user_connected(from) || !is_user_connected(to))
    {
        if (from && is_user_connected(from))
            hnsm_say(from, "RC_DECLINED");
        return;
    }
    DoSwap(from, to);
}

public Task_AskTimeout()
{
    if (g_iTo && is_user_connected(g_iTo))
    {
        g_iRcScreen[g_iTo] = RC_SCREEN_PICK;
        show_menu(g_iTo, 0, "^n", 1);
    }
    if (g_iFrom)
        hnsm_say(g_iFrom, "RC_DECLINED");
    g_iFrom = g_iTo = 0;
}

DoSwap(from, to)
{
    new st = hnsm_get_state();
    new team = is_user_connected(from) ? hnsm_get_team(from) : HT_NONE;

    if ((st != HS_WAIT && st != HS_LIVE && st != HS_PAUSED) || team == HT_NONE
        || !is_user_connected(from) || is_user_connecting(from)
        || !is_user_connected(to) || is_user_connecting(to) || hnsm_get_team(to) != HT_NONE)
        return;

    if (!hnsm_set_team(to, team))
        return;
    hnsm_set_team(from, HT_NONE);
    if (is_user_alive(from))
        user_silentkill(from);
    rg_set_user_team(from, TEAM_SPECTATOR, MODEL_AUTO, true, false);
    set_entvar(from, var_effects, get_entvar(from, var_effects) | EF_NODRAW);
    set_entvar(from, var_movetype, MOVETYPE_NOCLIP);
    set_entvar(from, var_solid, SOLID_NOT);
    set_entvar(from, var_deadflag, DEAD_DEAD);
    set_entvar(from, var_takedamage, DAMAGE_NO);
    set_entvar(from, var_iuser1, OBS_ROAMING);
    set_entvar(from, var_iuser2, 0);
    set_entvar(from, var_flags, get_entvar(from, var_flags) & ~FL_FROZEN);
    set_member(from, m_iJoiningState, JOINED);
    set_member(from, m_afPhysicsFlags, get_member(from, m_afPhysicsFlags) | PFLAG_OBSERVER);
    rg_set_observer_mode(from, OBS_ROAMING);
    client_cmd(from, "spec_mode 4");
    new TeamName:side = (hnsm_team_side(team) == HSIDE_T) ? TEAM_TERRORIST : TEAM_CT;
    new bool:was_alive = bool:is_user_alive(to);
    rg_set_user_team(to, side, MODEL_AUTO, true, false);
    set_entvar(to, var_effects, 0);
    set_entvar(to, var_movetype, MOVETYPE_WALK);
    set_entvar(to, var_solid, SOLID_SLIDEBOX);
    set_entvar(to, var_deadflag, DEAD_NO);
    set_entvar(to, var_takedamage, DAMAGE_AIM);
    set_entvar(to, var_iuser1, 0);
    set_entvar(to, var_iuser2, 0);
    set_entvar(to, var_flags, get_entvar(to, var_flags) & ~FL_FROZEN);
    set_member(to, m_iJoiningState, JOINED);
    set_member(to, m_afPhysicsFlags, get_member(to, m_afPhysicsFlags) & ~PFLAG_OBSERVER);
    if (!was_alive)
        spawn(to);
    else
        rg_round_respawn(to);

    new a[32], b[32];
    get_user_name(from, a, charsmax(a));
    get_user_name(to, b, charsmax(b));
    hnsm_say(0, "RC_DONE", b, a);
}

public hnsm_recontrol_client_disconnected(id)
{
    g_iRcScreen[id] = RC_SCREEN_PICK;
    g_iRcPage[id] = 0;
    if (id == g_iFrom || id == g_iTo)
    {
        remove_task(TASK_ASK);
        if (id == g_iTo && g_iFrom && is_user_connected(g_iFrom))
            hnsm_say(g_iFrom, "RC_DECLINED");
        g_iFrom = g_iTo = 0;
    }
}

public plugin_init()
{
    register_plugin("HNSM Social", HNSM_VERSION, "HNSM");
    hnsm_chat_init();
    hnsm_info_init();
    hnsm_recontrol_init();
}

public client_putinserver(id)
{
    hnsm_info_client_putinserver(id);
}

public client_disconnected(id)
{
    hnsm_chat_client_disconnected(id);
    hnsm_recontrol_client_disconnected(id);
}
