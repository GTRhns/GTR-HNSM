#if defined _hnsm_included
    #endinput
#endif
#define _hnsm_included

#include <amxmodx>
#include <amxmisc>

// every plugin except the core needs the core library (load hnsm_core first in plugins.ini)
#if !defined HNSM_CORE_PLUGIN
    #pragma reqlib hnsm
#endif

/* ============================================================
 *  HNSM - HNS Match System (own implementation)
 *  Shared constants / natives / forwards / helpers
 * ============================================================ */

#define HNSM_VERSION   "1.0.0"
#define HNSM_PREFIX    "^4[HNSM]^1"

/* ---- match states ---- */
#define HS_IDLE        0   // no mix running (warm-up / public)
#define HS_SETUP       1   // mix started, teams are being formed
#define HS_KNIFE       2   // knife round (captain duel or team knife)
#define HS_SIDEPICK    3   // knife winner picks starting side
#define HS_MAPPICK     4   // knife winner picks map (optional)
#define HS_WAIT        5   // waiting for players to (re)connect
#define HS_LIVE        6   // match is live
#define HS_PAUSED      7   // match paused
#define HS_ENDED       8   // match finished (short, goes back to IDLE)

/* ---- team distribution ---- */
#define HD_CAPTAIN     0
#define HD_KNIFE       1

/* ---- scoring rules ----
 *  Round based. A round is won by CT (all T caught) or by T (survive until time is up).
 *  CT team wins  -> the sides are swapped for the next round.
 *  T  team wins  -> sides stay as they are.
 *  The score belongs to the TEAM (not to the side) and follows it across swaps.
 *  First team that reaches hnsm_winscore (clamped 5..10) wins the match. */
#define HNSM_SCORE_MIN 5
#define HNSM_SCORE_MAX 10

/* ---- logical teams (independent from CS sides) ---- */
#define HT_NONE        0
#define HT_A           1
#define HT_B           2

/* ---- sides (same numbers as CS TeamName: 1 = T/hider, 2 = CT/seeker) ---- */
#define HSIDE_T        1
#define HSIDE_CT       2

/* ============================================================
 *  Natives (implemented by hnsm_core.amxx)
 * ============================================================ */

native hnsm_get_state();
native bool:hnsm_in_training();           // 1 = training/warm-up mode (Match_fun), 0 = public
native hnsm_get_dist();
native hnsm_get_winscore();              // score needed to win (5..10)
native hnsm_get_round();                 // current round number (1-based), 0 if no match
native hnsm_get_round_time();            // seconds elapsed in the running round
native hnsm_get_team(id);                // HT_*
native hnsm_set_team(id, team);          // assign logical team (HT_NONE removes)
native hnsm_team_side(team);             // HSIDE_T / HSIDE_CT of a logical team
native hnsm_team_count(team);            // connected players in that logical team
native hnsm_get_score(team);             // rounds won by that team (follows the team)
native hnsm_get_team_name(team, name[], len);
native hnsm_get_captain(team);
native hnsm_set_captain(team, id);

native hnsm_begin_setup(dist);           // start a mix (HD_CAPTAIN / HD_KNIFE)
native hnsm_start_duel();                // captain mode: knife duel between the two captains
native hnsm_teams_ready();               // captain mode: teams are formed -> side pick
native hnsm_force_start();               // skip waiting, go live now
native hnsm_stop(bool:silent = false);   // abort mix / match, back to IDLE
native hnsm_pause(bool:pause);           // pause / resume a live match
native hnsm_swap_sides();                // TOGGLE a queued swap of T/CT (takes effect next round)
native hnsm_queue_swap();                // queue a swap (never cancels one, used by hnsm_balance)
native hnsm_surrender(team);             // team gives up -> opponent wins

/* An external duel (race, arena, ...) replaces the knife duel of the captain mode.
 * While the state is HS_KNIFE the duel plugin calls this when it knows the winner. */
native hnsm_duel_result(winner_team);

native hnsm_set_score(team, score);     // watcher correction of a team score
native hnsm_restart_round();             // replay the current round without scoring it
native hnsm_set_team_name(team, const name[]);

/* A match player asks for a pause (limited per team, see hnsm_player_pauses).
 * Returns 1 = paused, 0 = not possible now, -1 = no pauses left, -2 = disabled */
native hnsm_player_pause(id);

/* Mix ban: banned players are never put into a team. minutes = 0 -> permanent */
native bool:hnsm_is_banned(id);
native hnsm_set_banned(id, bool:banned, minutes = 0);

/* ============================================================
 *  Forwards (core -> other plugins)
 * ============================================================ */

forward hnsm_state_changed(old_state, new_state);
forward hnsm_knife_result(winner_team, dist);           // knife round finished
forward hnsm_round_start(round, t_team);
forward hnsm_round_end(round, winner_team, bool:t_won, elapsed);   // winner_team = team that won the round
forward hnsm_match_end(winner_team, bool:surrender);    // winner_team: HT_NONE = draw / aborted
forward hnsm_team_changed(id, old_team, new_team);
forward hnsm_own(id, victim);                           // hnsm_ownage: hider stood on a seeker's head

/* ============================================================
 *  Helpers
 * ============================================================ */

#define HNSM_ADMIN_FLAGS (ADMIN_IMMUNITY | ADMIN_RESERVATION | ADMIN_LEVEL_A | ADMIN_LEVEL_B)

stock bool:hnsm_is_admin(id)
{
    return bool:(get_user_flags(id) & HNSM_ADMIN_FLAGS);
}

stock bool:hnsm_is_watcher(id)
{
    if (hnsm_is_admin(id))
        return true;
    new flags[16];
    get_cvar_string("hnsm_watcher_flag", flags, charsmax(flags));
    new bits = read_flags(flags);
    new uf = get_user_flags(id);
    return bool:((uf & ADMIN_RCON) || (bits && (uf & bits)));
}

/* Writes a line into addons/amxmodx/logs/hnsm.log (match events for disputes) */
stock hnsm_log(const fmt[], any:...)
{
    static msg[256];
    vformat(msg, charsmax(msg), fmt, 2);
    log_to_file("hnsm.log", "%s", msg);
}

/* Colored, multilingual print. `key` is a key from hnsm.txt (falls back to the raw text).
 * id = 0 prints to everybody. */
stock hnsm_say(const id, const key[], any:...)
{
    static fmt[256], msg[320];

    if (id)
    {
        if (!is_user_connected(id) || is_user_bot(id))
            return;
        if (!LookupLangKey(fmt, charsmax(fmt), key, id))
            copy(fmt, charsmax(fmt), key);
        vformat(msg, charsmax(msg), fmt, 3);
        client_print_color(id, print_team_default, "%s %s", HNSM_PREFIX, msg);
        return;
    }

    for (new i = 1; i <= MaxClients; i++)
    {
        if (!is_user_connected(i) || is_user_bot(i))
            continue;
        if (!LookupLangKey(fmt, charsmax(fmt), key, i))
            copy(fmt, charsmax(fmt), key);
        vformat(msg, charsmax(msg), fmt, 3);
        client_print_color(i, print_team_default, "%s %s", HNSM_PREFIX, msg);
    }
}

/* Same as hnsm_say but with a custom prefix. id = 0 prints to everybody. */
stock hnsm_say_prefix(const id, const prefix[], const key[], any:...)
{
    static fmt[256], msg[320];

    if (id)
    {
        if (!is_user_connected(id) || is_user_bot(id))
            return;
        if (!LookupLangKey(fmt, charsmax(fmt), key, id))
            copy(fmt, charsmax(fmt), key);
        vformat(msg, charsmax(msg), fmt, 4);
        client_print_color(id, print_team_default, "%s %s", prefix, msg);
        return;
    }

    for (new i = 1; i <= MaxClients; i++)
    {
        if (!is_user_connected(i) || is_user_bot(i))
            continue;
        if (!LookupLangKey(fmt, charsmax(fmt), key, i))
            copy(fmt, charsmax(fmt), key);
        vformat(msg, charsmax(msg), fmt, 4);
        client_print_color(i, print_team_default, "%s %s", prefix, msg);
    }
}

/* Raw colored broadcast without a prefix, per-player language. */
stock hnsm_print_all(const key[], any:...)
{
    static fmt[256], msg[320];
    for (new i = 1; i <= MaxClients; i++)
    {
        if (!is_user_connected(i) || is_user_bot(i))
            continue;
        if (!LookupLangKey(fmt, charsmax(fmt), key, i))
            copy(fmt, charsmax(fmt), key);
        vformat(msg, charsmax(msg), fmt, 2);
        client_print_color(i, print_team_default, "%s", msg);
    }
}

/* Broadcast a normal HUD message (show_hudmessage) in each player's language. */
stock HnsmShowHudAll(const key[], any:...)
{
    static fmt[256], msg[320];
    for (new i = 1; i <= MaxClients; i++)
    {
        if (!is_user_connected(i) || is_user_bot(i))
            continue;
        if (!LookupLangKey(fmt, charsmax(fmt), key, i))
            copy(fmt, charsmax(fmt), key);
        vformat(msg, charsmax(msg), fmt, 2);
        show_hudmessage(i, "%s", msg);
    }
}

/* Look up `key` from hnsm.txt for client `id` (0 = LANG_SERVER). Falls back to
 * `fallback` when given, otherwise to the key itself. */
stock HnsmText(const id, const key[], out[], len, const fallback[] = "")
{
    new langid = id ? id : LANG_SERVER;
    if (!LookupLangKey(out, len, key, langid) || !out[0])
        copy(out, len, fallback[0] ? fallback : key);
}

/* Same as HnsmText, but the translated string is treated as a format string
 * and vformat()ed with the remaining arguments. */
stock HnsmTextFmt(const id, const key[], out[], len, const fallback[] = "", any:...)
{
    new fmt[256], langid = id ? id : LANG_SERVER;
    if (!LookupLangKey(fmt, charsmax(fmt), key, langid) || !fmt[0])
        copy(fmt, charsmax(fmt), fallback[0] ? fallback : key);
    vformat(out, len, fmt, 6);
}

/* Send a DHUD message (with the current set_dhudmessage settings) to every
 * connected player in their own language. */
stock HnsmHudAll(const key[], any:...)
{
    static fmt[256], msg[256];
    for (new i = 1; i <= MaxClients; i++)
    {
        if (!is_user_connected(i) || is_user_bot(i))
            continue;
        if (!LookupLangKey(fmt, charsmax(fmt), key, i))
            copy(fmt, charsmax(fmt), key);
        vformat(msg, charsmax(msg), fmt, 2);
        show_dhudmessage(i, "%s", msg);
    }
}

// "<menu colour code><translated text>" for menu titles / items without arguments
stock hnsm_mt(id, const prefix[], const key[], out[], len)
{
    return formatex(out, len, "%s%L", prefix, id, key);
}

stock hnsm_fmt_time(secs, out[], len)
{
    formatex(out, len, "%02d:%02d", secs / 60, secs % 60);
}

/* Every connected, non-bot, non-HLTV player count helper */
stock hnsm_player_ids(ids[32], &num)
{
    num = 0;
    for (new i = 1; i <= MaxClients; i++)
    {
        if (!is_user_connected(i) || is_user_hltv(i))
            continue;
        ids[num++] = i;
    }
}
