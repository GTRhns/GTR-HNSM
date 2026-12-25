#include <amxmodx>
#include <amxmisc>
#include <reapi>
#include <hnsm>

/* ============================================================================
 *  HNSM Stats - per-match statistics, lifetime rank and automatic demos
 *
 *  Per player and match: kills, deaths, knife damage, rounds as hider (T),
 *  rounds survived as T and total survival seconds.
 *
 *  Output:  console table + chat summary at the end of the match,
 *           CSV file in addons/amxmodx/data/hnsm/  (one per match),
 *           lifetime totals in data/hnsm/players.txt (/rank, /top),
 *           automatic client demos while the match is live (hnsm_demo 1).
 *
 *           optional MySQL ranking (hnsm_sql 1):  /pts  your points & place   /toppts  best ten by points
 *           match history in data/hnsm/history.txt  (/last = the last three matches)
 *  Chat:    /stats  current match table   /rank  your lifetime totals   /top  best ten
 * ========================================================================== */

#include <amxmodx>
#include <amxmisc>
#include <reapi>
#include <sqlx>
#include <hnsm>

#define PLUGIN_NAME     "HNSM Stats"
#define PLUGIN_AUTHOR   "HNSM"

enum _:Life
{
    L_MATCHES,
    L_WINS,
    L_LOSSES,
    L_KILLS,
    L_DEATHS,
    L_SURV,
    L_OWNS,
    L_NAME[32],
    L_KEY[40]
}

enum _:Rec
{
    R_TEAM,
    R_KILLS,
    R_DEATHS,
    R_DMG,
    R_TROUNDS,       // rounds played as T
    R_SURV_R,        // rounds survived as T
    R_SURV_S,        // seconds survived as T
    R_OWN,           // ownages (stood on a seeker's head)
    R_FLASH,         // enemies blinded by a good flash
    R_FLASH_S,       // seconds the enemies were blinded
    R_NAME[32],
    R_KEY[40]
}

new Array:g_aRec;
new g_iTTime[3];          // seconds each team has survived as T (index = HT_A / HT_B)
new Array:g_aRounds;   // per round: round, winner team, t_won, seconds
new Trie:g_tRec;
new g_iRec[MAX_PLAYERS + 1];            // slot -> record index (-1 = none)
new bool:g_bWasT[MAX_PLAYERS + 1];      // was hider in the current round
new Array:g_aLife;                     // lifetime totals, loaded from / saved to players.txt
new Trie:g_tLife;
new g_pDemo;

// ---- optional MySQL ranking
new g_pSql, g_pSqlHost, g_pSqlUser, g_pSqlPass, g_pSqlDb;
new g_pPtsWin, g_pPtsLoss, g_pPtsKill, g_pPtsOwn;
new Handle:g_hSql;
new g_szDemo[64];

public hnsm_stats_init()
{
    register_dictionary("hnsm.txt");

    g_pDemo = register_cvar("hnsm_demo", "0");

    g_pSql     = register_cvar("hnsm_sql",      "0");
    g_pSqlHost = register_cvar("hnsm_sql_host", "localhost");
    g_pSqlUser = register_cvar("hnsm_sql_user", "hnsm");
    g_pSqlPass = register_cvar("hnsm_sql_pass", "", FCVAR_PROTECTED);
    g_pSqlDb   = register_cvar("hnsm_sql_db",   "hns");
    g_pPtsWin  = register_cvar("hnsm_pts_win",  "25");     // points for a won match
    g_pPtsLoss = register_cvar("hnsm_pts_loss", "15");     // points taken for a lost match
    g_pPtsKill = register_cvar("hnsm_pts_kill", "1");      // per kill
    g_pPtsOwn  = register_cvar("hnsm_pts_own",  "1");      // per ownage

    g_aRec = ArrayCreate(Rec);
    g_aRounds = ArrayCreate(4);
    g_tRec = TrieCreate();
    arrayset(g_iRec, -1, sizeof g_iRec);

    g_aLife = ArrayCreate(Life);
    g_tLife = TrieCreate();

    RegisterHookChain(RG_CBasePlayer_Killed,     "RG_Killed_Post", true);
    RegisterHookChain(RG_PlayerBlind,            "RG_Blind_Post",  true);
    RegisterHookChain(RG_CBasePlayer_TakeDamage, "RG_Damage_Post", true);

    register_clcmd("say /stats",      "Cmd_Stats");
    register_clcmd("say_team /stats", "Cmd_Stats");
    register_clcmd("say /last",       "Cmd_Last");
    register_clcmd("say /rounds",     "Cmd_Rounds");
    register_clcmd("say /timers",     "Cmd_Timers");
    register_clcmd("say_team /last",  "Cmd_Last");
    register_clcmd("say /pts",        "Cmd_Pts");
    register_clcmd("say_team /pts",   "Cmd_Pts");
    register_clcmd("say /toppts",     "Cmd_TopPts");
    register_clcmd("say /top",        "Cmd_Top");
    register_clcmd("say_team /top",   "Cmd_Top");
    register_clcmd("say /rank",       "Cmd_Rank");
    register_clcmd("say_team /rank",  "Cmd_Rank");
}

public hnsm_stats_cfg()
{
    LoadLife();
    SqlInit();
}

public hnsm_stats_end()
{
    ArrayDestroy(g_aRec);
    TrieDestroy(g_tRec);
    ArrayDestroy(g_aLife);
    TrieDestroy(g_tLife);
    if (g_hSql != Empty_Handle)
        SQL_FreeHandle(g_hSql);
}

// ============================================================ records
ClearRecords()
{
    ArrayClear(g_aRec);
    ArrayClear(g_aRounds);
    g_iTTime[HT_A] = 0;
    g_iTTime[HT_B] = 0;
    TrieClear(g_tRec);
    arrayset(g_iRec, -1, sizeof g_iRec);
    arrayset(g_bWasT, false, sizeof g_bWasT);
}

// returns the record index of a player, creating it on first use
GetRecIndex(id)
{
    new key[40];
    GetKey(id, key, charsmax(key));

    new idx = g_iRec[id];
    if (idx >= 0 && idx < ArraySize(g_aRec))
    {
        new rec[Rec];
        ArrayGetArray(g_aRec, idx, rec);
        if (equal(rec[R_KEY], key))
            return idx;
    }

    if (TrieGetCell(g_tRec, key, idx))
    {
        g_iRec[id] = idx;
        return idx;
    }

    new rec[Rec];
    rec[R_TEAM] = hnsm_get_team(id);
    get_user_name(id, rec[R_NAME], charsmax(rec[R_NAME]));
    copy(rec[R_KEY], charsmax(rec[R_KEY]), key);

    idx = ArrayPushArray(g_aRec, rec);
    TrieSetCell(g_tRec, key, idx);
    g_iRec[id] = idx;
    return idx;
}

GetKey(id, key[], len)
{
    get_user_authid(id, key, len);
    if (key[0] == EOS || containi(key, "LAN") != -1 || containi(key, "PENDING") != -1 || containi(key, "BOT") != -1)
        get_user_name(id, key, len);
}

AddToRec(id, field, amount)
{
    new idx = GetRecIndex(id);
    ArraySetCell(g_aRec, idx, ArrayGetCell(g_aRec, idx, field) + amount, field);
}

bool:MatchRunning()
{
    return (hnsm_get_state() == HS_LIVE);
}

// ============================================================ events
public hnsm_state_changed(old_state, new_state)
{
    // a fresh match begins when we leave WAIT for LIVE
    if (new_state == HS_LIVE && old_state == HS_WAIT)
    {
        ClearRecords();
        StartDemos();
    }
    else if (new_state == HS_IDLE)
    {
        StopDemos();
    }
}

public hnsm_stats_round_start(round, t_team)
{
    for (new i = 1; i <= MaxClients; i++)
    {
        g_bWasT[i] = false;

        if (!is_user_connected(i) || !is_user_alive(i))
            continue;

        new team = hnsm_get_team(i);
        if (team == HT_NONE)
            continue;

        GetRecIndex(i);       // make sure the record exists and the team is stored
        if (team == t_team)
        {
            g_bWasT[i] = true;
            AddToRec(i, R_TROUNDS, 1);
        }
    }
}

public hnsm_round_end(round, winner_team, bool:t_won, elapsed)
{
    new rr[4];
    rr[0] = round; rr[1] = winner_team; rr[2] = t_won ? 1 : 0; rr[3] = elapsed;
    if (winner_team == HT_A || winner_team == HT_B)
    {
        new tteam = t_won ? winner_team : (winner_team == HT_A ? HT_B : HT_A);
        g_iTTime[tteam] += elapsed;
    }
    ArrayPushArray(g_aRounds, rr);

    // everybody who is still alive as hider survived the round
    for (new i = 1; i <= MaxClients; i++)
    {
        if (!g_bWasT[i] || !is_user_connected(i) || !is_user_alive(i))
            continue;

        AddToRec(i, R_SURV_S, elapsed);
        AddToRec(i, R_SURV_R, 1);
    }
}

public RG_Killed_Post(victim, killer, gib)
{
    if (!MatchRunning() || victim == killer)
        return;

    if (hnsm_get_team(victim) != HT_NONE)
    {
        AddToRec(victim, R_DEATHS, 1);
        if (g_bWasT[victim])
            AddToRec(victim, R_SURV_S, hnsm_get_round_time());
    }

    if (killer >= 1 && killer <= MaxClients && is_user_connected(killer) && hnsm_get_team(killer) != HT_NONE)
        AddToRec(killer, R_KILLS, 1);
}

public RG_Damage_Post(victim, inflictor, attacker, Float:damage, damage_type)
{
    if (!MatchRunning() || victim == attacker)
        return;
    if (attacker < 1 || attacker > MaxClients || !is_user_connected(attacker))
        return;
    if (hnsm_get_team(attacker) == HT_NONE || hnsm_get_team(victim) == HT_NONE)
        return;

    AddToRec(attacker, R_DMG, floatround(damage));
}

public hnsm_own(id, victim)
{
    if (MatchRunning() && hnsm_get_team(id) != HT_NONE)
        AddToRec(id, R_OWN, 1);
}

// a flash only counts when it really blinds a player of the other team
public RG_Blind_Post(index, inflictor, attacker, Float:fadeTime, Float:fadeHold, alpha, Float:color[3])
{
    if (!MatchRunning() || index == attacker || attacker < 1 || attacker > MaxClients || !is_user_connected(attacker))
        return;

    new ta = hnsm_get_team(attacker), tv = hnsm_get_team(index);
    if (ta == HT_NONE || tv == HT_NONE || ta == tv || alpha < 200 || fadeHold < 1.0)
        return;

    AddToRec(attacker, R_FLASH, 1);
    AddToRec(attacker, R_FLASH_S, floatround(fadeHold));
}

public hnsm_stats_client_disconnected(id)
{
    g_iRec[id] = -1;     // the record itself stays, it is found again through the key
}

// ============================================================ demos
StartDemos()
{
    if (!get_pcvar_num(g_pDemo))
        return;

    new map[32], stamp[24];
    get_mapname(map, charsmax(map));
    get_time("%Y%m%d_%H%M%S", stamp, charsmax(stamp));
    formatex(g_szDemo, charsmax(g_szDemo), "hnsm_%s_%s", map, stamp);

    for (new i = 1; i <= MaxClients; i++)
    {
        if (!is_user_connected(i) || is_user_bot(i) || is_user_hltv(i))
            continue;
        client_cmd(i, "stop;record ^"%s^"", g_szDemo);
    }
}

StopDemos()
{
    if (g_szDemo[0] == EOS)
        return;

    for (new i = 1; i <= MaxClients; i++)
    {
        if (!is_user_connected(i) || is_user_bot(i) || is_user_hltv(i))
            continue;
        client_cmd(i, "stop");
    }
    g_szDemo[0] = EOS;
}

public hnsm_stats_client_putinserver(id)
{
    // somebody joins while a match is running -> give him a demo as well
    if (g_szDemo[0] != EOS && get_pcvar_num(g_pDemo) && !is_user_bot(id) && !is_user_hltv(id))
        set_task(3.0, "Task_LateDemo", id);
}

public Task_LateDemo(id)
{
    if (is_user_connected(id) && g_szDemo[0] != EOS)
        client_cmd(id, "stop;record ^"%s_%d^"", g_szDemo, id);
}

// ============================================================ match end
public hnsm_match_end(winner_team, bool:surrender)
{
    if (ArraySize(g_aRec) == 0)
        return;

    PrintTable(0);
    SaveCsv();
    if (winner_team != HT_NONE)
    {
        AppendHistory(winner_team, surrender);
        UpdateLifetime(winner_team);
        SqlSaveMatch(winner_team, surrender);
    }

    StopDemos();
}

PrintTable(target)
{
    new rec[Rec], n = ArraySize(g_aRec), line[160];

    new a[32], b[32];
    hnsm_get_team_name(HT_A, a, charsmax(a));
    hnsm_get_team_name(HT_B, b, charsmax(b));

    console_print_all(target, "^n=== HNS MATCH: %s %d : %d %s ===", a, hnsm_get_score(HT_A), hnsm_get_score(HT_B), b);
    console_print_all(target, "%-4s %-24s %5s %6s %6s %4s %5s %5s %8s", "Team", "Player", "Kills", "Deaths", "Dmg", "Own", "Flash", "Surv", "SurvTime");

    new best = -1, bestKills = -1;
    for (new i = 0; i < n; i++)
    {
        ArrayGetArray(g_aRec, i, rec);

        new tm[8];
        hnsm_fmt_time(rec[R_SURV_S], tm, charsmax(tm));
        formatex(line, charsmax(line), "%-4s %-24s %5d %6d %6d %4d %5d %2d/%-2d %8s",
            rec[R_TEAM] == HT_A ? "A" : "B", rec[R_NAME], rec[R_KILLS], rec[R_DEATHS], rec[R_DMG],
            rec[R_OWN], rec[R_FLASH], rec[R_SURV_R], rec[R_TROUNDS], tm);
        console_print_all(target, "%s", line);

        if (rec[R_KILLS] > bestKills)
        {
            bestKills = rec[R_KILLS];
            best = i;
        }
    }

    if (best >= 0 && bestKills > 0)
    {
        ArrayGetArray(g_aRec, best, rec);
        hnsm_say(target, "MVP_LINE", rec[R_NAME], bestKills);
    }
    hnsm_say(target, "STATS_CONSOLE");
}

console_print_all(target, const fmt[], any:...)
{
    static msg[192];
    vformat(msg, charsmax(msg), fmt, 3);

    if (target)
    {
        console_print(target, "%s", msg);
        return;
    }

    for (new i = 1; i <= MaxClients; i++)
        if (is_user_connected(i) && !is_user_bot(i))
            console_print(i, "%s", msg);
}

SaveCsv()
{
    new dir[128], path[160], map[32], stamp[24];
    get_localinfo("amxx_datadir", dir, charsmax(dir));
    format(dir, charsmax(dir), "%s/hnsm", dir);
    if (!dir_exists(dir))
        mkdir(dir);

    get_mapname(map, charsmax(map));
    get_time("%Y%m%d_%H%M%S", stamp, charsmax(stamp));
    formatex(path, charsmax(path), "%s/%s_%s.csv", dir, stamp, map);

    new fp = fopen(path, "wt");
    if (!fp)
        return;

    fprintf(fp, "team,player,key,kills,deaths,damage,own,flashes,flash_seconds,rounds_as_t,survived_rounds,survived_seconds^n");

    new rec[Rec];
    for (new i = 0; i < ArraySize(g_aRec); i++)
    {
        ArrayGetArray(g_aRec, i, rec);
        replace_all(rec[R_NAME], charsmax(rec[R_NAME]), ",", " ");
        fprintf(fp, "%s,%s,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d^n", rec[R_TEAM] == HT_A ? "A" : "B",
            rec[R_NAME], rec[R_KEY], rec[R_KILLS], rec[R_DEATHS], rec[R_DMG], rec[R_OWN], rec[R_FLASH], rec[R_FLASH_S],
            rec[R_TROUNDS], rec[R_SURV_R], rec[R_SURV_S]);
    }
    fclose(fp);
}

// ============================================================ lifetime totals
// file format (one player per line):  key|matches|wins|losses|kills|deaths|survived_seconds|owns|name
GetLifePath(path[], len)
{
    get_localinfo("amxx_datadir", path, len);
    format(path, len, "%s/hnsm", path);
    if (!dir_exists(path))
        mkdir(path);
    format(path, len, "%s/players.txt", path);
}

LoadLife()
{
    new path[160];
    GetLifePath(path, charsmax(path));

    new fp = fopen(path, "rt");
    if (!fp)
        return;

    new line[256], part[9][64], life[Life];
    while (!feof(fp))
    {
        fgets(fp, line, charsmax(line));
        trim(line);
        if (line[0] == EOS)
            continue;

        if (explode_string(line, "|", part, 9, 63, true) < 9)
            continue;

        copy(life[L_KEY], charsmax(life[L_KEY]), part[0]);
        life[L_MATCHES] = str_to_num(part[1]);
        life[L_WINS]    = str_to_num(part[2]);
        life[L_LOSSES]  = str_to_num(part[3]);
        life[L_KILLS]   = str_to_num(part[4]);
        life[L_DEATHS]  = str_to_num(part[5]);
        life[L_SURV]    = str_to_num(part[6]);
        life[L_OWNS]    = str_to_num(part[7]);
        copy(life[L_NAME], charsmax(life[L_NAME]), part[8]);

        new idx = ArrayPushArray(g_aLife, life);
        TrieSetCell(g_tLife, life[L_KEY], idx);
    }
    fclose(fp);
}

SaveLife()
{
    new path[160];
    GetLifePath(path, charsmax(path));

    new fp = fopen(path, "wt");
    if (!fp)
        return;

    new life[Life];
    for (new i = 0; i < ArraySize(g_aLife); i++)
    {
        ArrayGetArray(g_aLife, i, life);
        fprintf(fp, "%s|%d|%d|%d|%d|%d|%d|%d|%s^n", life[L_KEY], life[L_MATCHES], life[L_WINS], life[L_LOSSES],
            life[L_KILLS], life[L_DEATHS], life[L_SURV], life[L_OWNS], life[L_NAME]);
    }
    fclose(fp);
}

UpdateLifetime(winner_team)
{
    new rec[Rec], life[Life];

    for (new i = 0; i < ArraySize(g_aRec); i++)
    {
        ArrayGetArray(g_aRec, i, rec);
        if (rec[R_TEAM] == HT_NONE)
            continue;

        new idx;
        if (TrieGetCell(g_tLife, rec[R_KEY], idx))
        {
            ArrayGetArray(g_aLife, idx, life);
        }
        else
        {
            arrayset(life, 0, sizeof life);
            copy(life[L_KEY], charsmax(life[L_KEY]), rec[R_KEY]);
            idx = ArrayPushArray(g_aLife, life);
            TrieSetCell(g_tLife, rec[R_KEY], idx);
        }

        life[L_MATCHES]++;
        if (rec[R_TEAM] == winner_team) life[L_WINS]++; else life[L_LOSSES]++;
        life[L_KILLS]  += rec[R_KILLS];
        life[L_DEATHS] += rec[R_DEATHS];
        life[L_SURV]   += rec[R_SURV_S];
        life[L_OWNS]   += rec[R_OWN];

        copy(life[L_NAME], charsmax(life[L_NAME]), rec[R_NAME]);
        replace_all(life[L_NAME], charsmax(life[L_NAME]), "|", " ");

        ArraySetArray(g_aLife, idx, life);
    }

    SaveLife();
}

// ============================================================ match history
// file format, one match per line:  time|map|teamA|teamB|scoreA|scoreB|winner(A/B)|surrender(0/1)
AppendHistory(winner_team, bool:surrender)
{
    new path[160];
    get_localinfo("amxx_datadir", path, charsmax(path));
    format(path, charsmax(path), "%s/hnsm", path);
    if (!dir_exists(path))
        mkdir(path);
    format(path, charsmax(path), "%s/history.txt", path);

    new fp = fopen(path, "at");
    if (!fp)
        return;

    new map[32], an[32], bn[32];
    get_mapname(map, charsmax(map));
    hnsm_get_team_name(HT_A, an, charsmax(an));
    hnsm_get_team_name(HT_B, bn, charsmax(bn));
    replace_all(an, charsmax(an), "|", " ");
    replace_all(bn, charsmax(bn), "|", " ");

    fprintf(fp, "%d|%s|%s|%s|%d|%d|%s|%d^n", get_systime(), map, an, bn,
        hnsm_get_score(HT_A), hnsm_get_score(HT_B), winner_team == HT_A ? "A" : "B", surrender ? 1 : 0);
    fclose(fp);
}

// /last : the last three matches
public Cmd_Last(id)
{
    new path[160];
    get_localinfo("amxx_datadir", path, charsmax(path));
    format(path, charsmax(path), "%s/hnsm/history.txt", path);

    new fp = fopen(path, "rt");
    if (!fp)
    {
        hnsm_say(id, "NO_HISTORY");
        return PLUGIN_HANDLED;
    }

    // keep the last three lines
    new lines[3][160], count = 0, line[160];
    while (!feof(fp))
    {
        fgets(fp, line, charsmax(line));
        trim(line);
        if (line[0] == EOS)
            continue;
        copy(lines[count % 3], charsmax(lines[]), line);
        count++;
    }
    fclose(fp);

    if (count == 0)
    {
        hnsm_say(id, "NO_HISTORY");
        return PLUGIN_HANDLED;
    }

    new first = (count > 3) ? count - 3 : 0;
    new part[8][40], when[24];
    for (new n = first; n < count; n++)
    {
        if (explode_string(lines[n % 3], "|", part, 8, 39, true) < 8)
            continue;

        format_time(when, charsmax(when), "%d.%m %H:%M", str_to_num(part[0]));
        hnsm_say(id, "LAST_LINE", when, part[1], part[2], str_to_num(part[4]), str_to_num(part[5]), part[3]);
    }
    return PLUGIN_HANDLED;
}

// ============================================================ commands
public Cmd_Stats(id)
{
    if (ArraySize(g_aRec) == 0)
    {
        hnsm_say(id, "NO_STATS");
        return PLUGIN_HANDLED;
    }
    PrintTable(id);
    return PLUGIN_HANDLED;
}

public Cmd_Rank(id)
{
    new key[40], idx, life[Life];
    GetKey(id, key, charsmax(key));

    if (!TrieGetCell(g_tLife, key, idx))
    {
        hnsm_say(id, "NO_RANK");
        return PLUGIN_HANDLED;
    }

    ArrayGetArray(g_aLife, idx, life);

    new tm[12];
    formatex(tm, charsmax(tm), "%dh%02dm", life[L_SURV] / 3600, (life[L_SURV] / 60) % 60);
    hnsm_say(id, "RANK_LINE", life[L_MATCHES], life[L_WINS], life[L_LOSSES], life[L_KILLS], life[L_DEATHS], life[L_OWNS], tm);
    return PLUGIN_HANDLED;
}

// /top : ten players with the most match wins (ties: more kills)
public Cmd_Top(id)
{
    new total = ArraySize(g_aLife);
    if (total == 0)
    {
        hnsm_say(id, "NO_RANK");
        return PLUGIN_HANDLED;
    }

    new bool:used[1024];
    new limit = min(total, sizeof used);
    new life[Life], best[Life];

    console_print(id, "^n=== HNSM TOP ===");
    console_print(id, "%-3s %-24s %6s %5s %6s", "#", "Player", "Wins", "Games", "Kills");

    for (new rank = 1; rank <= min(limit, 10); rank++)
    {
        new pick = -1;
        for (new i = 0; i < limit; i++)
        {
            if (used[i])
                continue;

            ArrayGetArray(g_aLife, i, life);
            if (pick == -1 || life[L_WINS] > best[L_WINS] || (life[L_WINS] == best[L_WINS] && life[L_KILLS] > best[L_KILLS]))
            {
                pick = i;
                best = life;
            }
        }

        if (pick == -1)
            break;

        used[pick] = true;
        console_print(id, "%-3d %-24s %6d %5d %6d", rank, best[L_NAME], best[L_WINS], best[L_MATCHES], best[L_KILLS]);
    }

    hnsm_say(id, "STATS_CONSOLE");
    return PLUGIN_HANDLED;
}

// ============================================================ optional MySQL ranking
// table hnsm_players: one row per player, points are collected over all matches
SqlInit()
{
    g_hSql = Empty_Handle;
    if (!get_pcvar_num(g_pSql))
        return;

    new host[64], user[32], pass[64], db[32];
    get_pcvar_string(g_pSqlHost, host, charsmax(host));
    get_pcvar_string(g_pSqlUser, user, charsmax(user));
    get_pcvar_string(g_pSqlPass, pass, charsmax(pass));
    get_pcvar_string(g_pSqlDb,   db,   charsmax(db));

    g_hSql = SQL_MakeDbTuple(host, user, pass, db);

    SQL_ThreadQuery(g_hSql, "Sql_Handler",
        "CREATE TABLE IF NOT EXISTS hnsm_players (steamkey VARCHAR(40) NOT NULL PRIMARY KEY, name VARCHAR(32) NOT NULL, \
matches INT NOT NULL DEFAULT 0, wins INT NOT NULL DEFAULT 0, losses INT NOT NULL DEFAULT 0, \
kills INT NOT NULL DEFAULT 0, deaths INT NOT NULL DEFAULT 0, owns INT NOT NULL DEFAULT 0, \
surv INT NOT NULL DEFAULT 0, pts INT NOT NULL DEFAULT 0, updated INT NOT NULL DEFAULT 0)");
    SQL_ThreadQuery(g_hSql, "Sql_Handler",
        "CREATE TABLE IF NOT EXISTS hnsm_matches (id INT NOT NULL AUTO_INCREMENT PRIMARY KEY, played INT NOT NULL, \
map VARCHAR(32) NOT NULL, team_a VARCHAR(32) NOT NULL, team_b VARCHAR(32) NOT NULL, \
score_a INT NOT NULL, score_b INT NOT NULL, winner CHAR(1) NOT NULL, surrender TINYINT NOT NULL DEFAULT 0)");
}

// strings that go into a query: strip everything that could break out of the quotes
SqlSafe(const src[], out[], len)
{
    copy(out, len, src);
    replace_all(out, len, "'", " ");
    replace_all(out, len, "^"", " ");
    replace_all(out, len, "\", " ");        // a backslash could escape the closing quote
    replace_all(out, len, ";", " ");
}

public Sql_Handler(failstate, Handle:query, error[], errnum, data[], size, Float:queuetime)
{
    if (failstate != TQUERY_SUCCESS)
        log_amx("[HNSM] SQL error %d: %s", errnum, error);
}

SqlSaveMatch(winner_team, bool:surrender)
{
    if (g_hSql == Empty_Handle)
        return;

    new map[32], an[40], bn[40], q[640];
    get_mapname(map, charsmax(map));
    hnsm_get_team_name(HT_A, an, charsmax(an));
    hnsm_get_team_name(HT_B, bn, charsmax(bn));
    SqlSafe(map, map, charsmax(map));
    SqlSafe(an, an, charsmax(an));
    SqlSafe(bn, bn, charsmax(bn));
    formatex(q, charsmax(q),
        "INSERT INTO hnsm_matches (played,map,team_a,team_b,score_a,score_b,winner,surrender) \
VALUES (%d,'%s','%s','%s',%d,%d,'%s',%d)",
        get_systime(), map, an, bn, hnsm_get_score(HT_A), hnsm_get_score(HT_B),
        winner_team == HT_A ? "A" : "B", surrender ? 1 : 0);
    SQL_ThreadQuery(g_hSql, "Sql_Handler", q);

    new rec[Rec], key[48], name[48];

    for (new i = 0; i < ArraySize(g_aRec); i++)
    {
        ArrayGetArray(g_aRec, i, rec);
        if (rec[R_TEAM] == HT_NONE)
            continue;

        new bool:won = (rec[R_TEAM] == winner_team);
        new delta = (won ? get_pcvar_num(g_pPtsWin) : -get_pcvar_num(g_pPtsLoss))
                  + rec[R_KILLS] * get_pcvar_num(g_pPtsKill)
                  + rec[R_OWN]   * get_pcvar_num(g_pPtsOwn);

        SqlSafe(rec[R_KEY],  key,  charsmax(key));
        SqlSafe(rec[R_NAME], name, charsmax(name));

        formatex(q, charsmax(q),
            "INSERT INTO hnsm_players (steamkey,name,matches,wins,losses,kills,deaths,owns,surv,pts,updated) \
VALUES ('%s','%s',1,%d,%d,%d,%d,%d,%d,GREATEST(0,%d),%d) \
ON DUPLICATE KEY UPDATE name=VALUES(name), matches=matches+1, wins=wins+%d, losses=losses+%d, \
kills=kills+%d, deaths=deaths+%d, owns=owns+%d, surv=surv+%d, pts=GREATEST(0,pts+(%d)), updated=%d",
            key, name, won ? 1 : 0, won ? 0 : 1, rec[R_KILLS], rec[R_DEATHS], rec[R_OWN], rec[R_SURV_S], delta, get_systime(),
            won ? 1 : 0, won ? 0 : 1, rec[R_KILLS], rec[R_DEATHS], rec[R_OWN], rec[R_SURV_S], delta, get_systime());

        SQL_ThreadQuery(g_hSql, "Sql_Handler", q);
    }
}

public Cmd_Pts(id)
{
    if (g_hSql == Empty_Handle)
    {
        hnsm_say(id, "SQL_OFF");
        return PLUGIN_HANDLED;
    }

    new key[40], safe[48], q[320], data[1];
    GetKey(id, key, charsmax(key));
    SqlSafe(key, safe, charsmax(safe));
    data[0] = get_user_userid(id);

    formatex(q, charsmax(q),
        "SELECT p.pts, p.wins, p.matches, (SELECT COUNT(*)+1 FROM hnsm_players WHERE pts > p.pts) \
FROM hnsm_players p WHERE p.steamkey='%s'", safe);
    SQL_ThreadQuery(g_hSql, "Pts_Handler", q, data, sizeof data);
    return PLUGIN_HANDLED;
}

public Pts_Handler(failstate, Handle:query, error[], errnum, data[], size, Float:queuetime)
{
    new id = find_player("k", data[0]);        // userid -> index
    if (!id)
        return;

    if (failstate != TQUERY_SUCCESS)
    {
        log_amx("[HNSM] SQL error %d: %s", errnum, error);
        return;
    }

    if (!SQL_NumResults(query))
    {
        hnsm_say(id, "NO_RANK");
        return;
    }

    hnsm_say(id, "PTS_LINE", SQL_ReadResult(query, 0), SQL_ReadResult(query, 3), SQL_ReadResult(query, 1), SQL_ReadResult(query, 2));
}

public Cmd_TopPts(id)
{
    if (g_hSql == Empty_Handle)
    {
        hnsm_say(id, "SQL_OFF");
        return PLUGIN_HANDLED;
    }

    new data[1];
    data[0] = get_user_userid(id);
    SQL_ThreadQuery(g_hSql, "TopPts_Handler",
        "SELECT name, pts, wins, matches FROM hnsm_players ORDER BY pts DESC LIMIT 10", data, sizeof data);
    return PLUGIN_HANDLED;
}

public TopPts_Handler(failstate, Handle:query, error[], errnum, data[], size, Float:queuetime)
{
    new id = find_player("k", data[0]);
    if (!id)
        return;

    if (failstate != TQUERY_SUCCESS)
    {
        log_amx("[HNSM] SQL error %d: %s", errnum, error);
        return;
    }

    console_print(id, "^n=== HNSM TOP POINTS ===");
    console_print(id, "%-3s %-24s %6s %6s %5s", "#", "Player", "Points", "Wins", "Games");

    new rank = 1, name[32];
    while (SQL_MoreResults(query))
    {
        SQL_ReadResult(query, 0, name, charsmax(name));
        console_print(id, "%-3d %-24s %6d %6d %5d", rank++, name, SQL_ReadResult(query, 1), SQL_ReadResult(query, 2), SQL_ReadResult(query, 3));
        SQL_NextRow(query);
    }
    hnsm_say(id, "STATS_CONSOLE");
}

// /rounds - round by round summary of the current / last match
public Cmd_Rounds(id)
{
    new n = ArraySize(g_aRounds);
    if (n == 0)
    {
        hnsm_say(id, "NO_ROUNDS");
        return PLUGIN_HANDLED;
    }

    new rr[4], name[32], tm[8];
    console_print(id, "^n=== HNS ROUNDS ===");
    for (new i = 0; i < n; i++)
    {
        ArrayGetArray(g_aRounds, i, rr);
        hnsm_get_team_name(rr[1], name, charsmax(name));
        hnsm_fmt_time(rr[3], tm, charsmax(tm));
        console_print(id, "#%-3d %-24s %s  %s", rr[0], name, rr[2] ? "hiders survived" : "seekers got everybody", tm);
    }
    hnsm_say(id, "STATS_CONSOLE");
    return PLUGIN_HANDLED;
}

// /timers - how long each team has survived as hider (T) in this match
public Cmd_Timers(id)
{
    if (ArraySize(g_aRounds) == 0)
    {
        hnsm_say(id, "NO_ROUNDS");
        return PLUGIN_HANDLED;
    }

    new na[32], nb[32], ta[16], tb[16];
    hnsm_get_team_name(HT_A, na, charsmax(na));
    hnsm_get_team_name(HT_B, nb, charsmax(nb));
    hnsm_fmt_time(g_iTTime[HT_A], ta, charsmax(ta));
    hnsm_fmt_time(g_iTTime[HT_B], tb, charsmax(tb));
    hnsm_say(id, "TIMERS_LINE", na, ta, nb, tb);
    return PLUGIN_HANDLED;
}
/* ============================================================================
 *  HNSM Ownage - a hider stands on the head of a moving seeker
 *
 *  Conditions (all cvars can be tuned):
 *    - the player is a Terrorist (hider) and a CT is the entity he stands on
 *    - the CT moves faster than hnsm_own_speed (default 80)
 *    - per hider: cooldown hnsm_own_cooldown seconds, at most hnsm_own_max per
 *      round, never twice in a row on the same seeker
 *  It counts during a live match (hnsm_own_always 1: also outside a mix).
 *  Other plugins (stats) receive the forward  hnsm_own(id, victim).
 * ========================================================================== */

#include <amxmodx>
#include <amxmisc>
#include <reapi>
#include <hnsm>

#define PLUGIN_NAME     "HNSM Ownage"
#define PLUGIN_AUTHOR   "HNSM"

new Float:g_flLast[MAX_PLAYERS + 1];
new g_iRoundCount[MAX_PLAYERS + 1];
new g_iLastVictim[MAX_PLAYERS + 1];

new g_pSpeed, g_pCooldown, g_pMax, g_pAlways;
new g_fwdOwn;

public hnsm_ownage_init()
{
    register_dictionary("hnsm.txt");

    g_pSpeed    = register_cvar("hnsm_own_speed",    "80");
    g_pCooldown = register_cvar("hnsm_own_cooldown", "3.0");
    g_pMax      = register_cvar("hnsm_own_max",      "5");
    g_pAlways   = register_cvar("hnsm_own_always",   "0");

    g_fwdOwn = CreateMultiForward("hnsm_own", ET_IGNORE, FP_CELL, FP_CELL);

    RegisterHookChain(RG_CBasePlayer_PreThink, "RG_PreThink_Post", true);
}

public hnsm_ownage_round_start(round, t_team)
{
    arrayset(g_iRoundCount, 0, sizeof g_iRoundCount);
    arrayset(g_iLastVictim, 0, sizeof g_iLastVictim);
}

public hnsm_ownage_client_disconnected(id)
{
    g_iRoundCount[id] = 0;
    g_iLastVictim[id] = 0;
    g_flLast[id] = 0.0;
}

public RG_PreThink_Post(id)
{
    if (!is_user_alive(id))
        return;

    if (get_member(id, m_iTeam) != TEAM_TERRORIST)
        return;

    if (hnsm_get_state() != HS_LIVE && !get_pcvar_num(g_pAlways))
        return;

    if (!(get_entvar(id, var_flags) & FL_ONGROUND))
        return;

    new victim = get_entvar(id, var_groundentity);
    if (victim < 1 || victim > MaxClients || !is_user_alive(victim))
        return;

    if (get_member(victim, m_iTeam) != TEAM_CT)
        return;

    if (g_iLastVictim[id] == victim || g_iRoundCount[id] >= get_pcvar_num(g_pMax))
        return;

    new Float:now = get_gametime();
    if (now - g_flLast[id] < get_pcvar_float(g_pCooldown))
        return;

    new Float:vel[3];
    get_entvar(victim, var_velocity, vel);
    vel[2] = 0.0;
    if (vector_length(vel) < get_pcvar_float(g_pSpeed))
        return;

    g_flLast[id] = now;
    g_iRoundCount[id]++;
    g_iLastVictim[id] = victim;

    new name[32], vname[32], ret;
    get_user_name(id, name, charsmax(name));
    get_user_name(victim, vname, charsmax(vname));

    ExecuteForward(g_fwdOwn, ret, id, victim);

    set_dhudmessage(0, 200, 100, -1.0, 0.60, 0, 0.0, 1.6, 0.1, 0.1);
    show_dhudmessage(id, "OWN!^n%s", vname);

    set_dhudmessage(200, 50, 50, -1.0, 0.65, 0, 0.0, 1.2, 0.1, 0.1);
    show_dhudmessage(victim, "YOU GOT OWNED^nby %s", name);

    hnsm_say(0, "OWN_LINE", name, vname);
}

public plugin_init()
{
    register_plugin("HNSM Stats", HNSM_VERSION, "HNSM");
    hnsm_stats_init();
    hnsm_ownage_init();
}

public plugin_cfg()
{
    hnsm_stats_cfg();
}

public plugin_end()
{
    hnsm_stats_end();
}

public client_putinserver(id)
{
    hnsm_stats_client_putinserver(id);
}

public client_disconnected(id)
{
    hnsm_stats_client_disconnected(id);
    hnsm_ownage_client_disconnected(id);
}

public hnsm_round_start(round, t_team)
{
    hnsm_stats_round_start(round, t_team);
    hnsm_ownage_round_start(round, t_team);
}
