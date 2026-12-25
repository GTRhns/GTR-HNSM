/* ============================================================================
 *  HNSM PreFog - standalone prestrafe / FOG (frames on ground) display
 *
 *  Does NOT depend on the other hnsm plugins; it can run on any server.
 *  Needs ReHLDS + ReGameDLL + ReAPI + AMXX 1.9.
 *
 *  - live horizontal speed on its own HUD (HUD / DHUD / integer),
 *    so 小跳 / MCJ / ground prestrafe still show speed after the result HUD fades
 *  - every jump shows: rating [P]erfect / [G]ood / [B]ad / [VB] very bad,
 *    FOG (frames on ground), speed on landing and speed after take-off
 *  - FOG is only a sample while that ground touch is still a real prestrafe
 *    (landed, 1..10 frames). Once it goes stale the result HUD drops the FOG
 *    number: 小跳 (1 duck) / DCJ / MCJ keep the speed, but that stand is not counted
 *  - rating, over-speed warning and speed text each have their own colour:
 *      * server default per colour (cvars, "R G B", "#RRGGBB" or a name)
 *      * every player can override each colour from /pf (palette)
 *  - speed above hnsm_pf_over (default 300) shows an "OVER" notice
 *  - spectators see the HUD of the player they watch
 *  - player settings are saved by SteamID (data/hnsm/prefog.txt)
 *
 *  Commands: /pf /pre /prefog (menu)  /showpre  /showspeed
 * ========================================================================== */

#include <amxmodx>
#include <amxmisc>
#include <reapi>

#define PLUGIN_NAME     "HNSM PreFog"
#define PLUGIN_VERSION  "1.3"
#define PLUGIN_AUTHOR   "HNSM"

// colour slots
enum _:Enum1
{
    C_PERFECT = 0,
    C_GOOD,
    C_BAD,
    C_VBAD,
    C_SPEED,
    C_COUNT
};

// rating
enum _:Enum2
{
    R_PERFECT = 0,
    R_GOOD,
    R_BAD,
    R_VBAD
};

// kind of the last take-off
enum _:Enum3
{
    K_RATED = 0,    // bhop / gstrafe with a rating
    K_JUMP,         // normal jump (stood too long, FOG not counted)
    K_DUCK,         // normal duck jump (FOG not counted)
    K_LADDER,
    K_CJ,           // 小跳: one duck press, speed only
    K_DCJ,          // two duck presses, speed only
    K_MCJ           // three or more duck presses, speed only
};

enum _:Enum4
{
    ST_DEFAULT = 0,
    ST_QUAKE,
    ST_NUMBER,
    ST_COUNT
};

// FOG thresholds: highest frame count that still gets Perfect / Good / Bad
enum _:Enum5
{
    TH_BHOP = 0,
    TH_DUCK,
    TH_SGS,
    TH_COUNT
};

// ---------------------------------------------------------------- palette / tables
#define PAL_COUNT 12

PalName(i, out[], len)
{
    switch (i)
    {
        case 0: copy(out, len, "white");
        case 1: copy(out, len, "red");
        case 2: copy(out, len, "green");
        case 3: copy(out, len, "lime");
        case 4: copy(out, len, "blue");
        case 5: copy(out, len, "cyan");
        case 6: copy(out, len, "yellow");
        case 7: copy(out, len, "gold");
        case 8: copy(out, len, "orange");
        case 9: copy(out, len, "pink");
        case 10: copy(out, len, "violet");
        case 11: copy(out, len, "gray");
        default: out[0] = 0;
    }
}

PalRgb(i, out[3])
{
    switch (i)
    {
        case 0: { out[0] = 255; out[1] = 255; out[2] = 255; }
        case 1: { out[0] = 255; out[1] = 40; out[2] = 40; }
        case 2: { out[0] = 0; out[1] = 220; out[2] = 0; }
        case 3: { out[0] = 150; out[1] = 255; out[2] = 0; }
        case 4: { out[0] = 0; out[1] = 130; out[2] = 255; }
        case 5: { out[0] = 0; out[1] = 220; out[2] = 255; }
        case 6: { out[0] = 255; out[1] = 255; out[2] = 0; }
        case 7: { out[0] = 255; out[1] = 190; out[2] = 0; }
        case 8: { out[0] = 255; out[1] = 120; out[2] = 0; }
        case 9: { out[0] = 255; out[1] = 100; out[2] = 200; }
        case 10: { out[0] = 200; out[1] = 80; out[2] = 255; }
        case 11: { out[0] = 170; out[1] = 170; out[2] = 170; }
        default: { out[0] = 255; out[1] = 255; out[2] = 255; }
    }
}

ColorLabel(id, i, out[], len)
{
    switch (i)
    {
        case 0: copy(out, len, "Perfect");
        case 1: copy(out, len, "Good");
        case 2: copy(out, len, "Bad");
        case 3: copy(out, len, "Very Bad");
        case 4: if (!LookupLangKey(out, len, "PF_COLOR_SPEED", id) || !out[0]) copy(out, len, "Speed");
        default: out[0] = 0;
    }
}

ColorCvarName(i, out[], len)
{
    switch (i)
    {
        case 0: copy(out, len, "hnsm_pf_color_perfect");
        case 1: copy(out, len, "hnsm_pf_color_good");
        case 2: copy(out, len, "hnsm_pf_color_bad");
        case 3: copy(out, len, "hnsm_pf_color_vbad");
        case 4: copy(out, len, "hnsm_pf_color_speed");
        default: out[0] = 0;
    }
}

ColorCvarDef(i, out[], len)
{
    switch (i)
    {
        case 0: copy(out, len, "0 255 0");
        case 1: copy(out, len, "255 255 0");
        case 2: copy(out, len, "255 140 0");
        case 3: copy(out, len, "255 40 40");
        case 4: copy(out, len, "0 150 250");
        default: out[0] = 0;
    }
}

RateWord(i, out[], len)
{
    switch (i)
    {
        case 0: copy(out, len, "Perfect");
        case 1: copy(out, len, "Good");
        case 2: copy(out, len, "Bad");
        default: copy(out, len, "Very Bad");
    }
}

ThrDef(i, out[], len)
{
    switch (i)
    {
        case 0: copy(out, len, "1 2 3");
        case 1: copy(out, len, "2 3 4");
        case 2: copy(out, len, "3 4 5");
        default: out[0] = 0;
    }
}

// ---------------------------------------------------------------- cvars
new g_pColor[C_COUNT];
new g_pThr[TH_COUNT];
new g_pX, g_pY, g_pSpeedX, g_pSpeedY, g_pShow, g_pOver, g_pDefSpeed, g_pDefPre;
new g_pSpeedCh, g_pResCh;

new g_iSrvColor[C_COUNT][3];      // parsed server colours
new g_iThr[TH_COUNT][3];          // parsed thresholds

// ---------------------------------------------------------------- state
new g_iRecSerial[MAX_PLAYERS + 1];
new g_iSeenSerial[MAX_PLAYERS + 1];
new g_iSeenTarget[MAX_PLAYERS + 1];

new bool:g_bSpeedOn[MAX_PLAYERS + 1];
new bool:g_bPreOn[MAX_PLAYERS + 1];
new g_iSpeedType[MAX_PLAYERS + 1];
new g_iPick[MAX_PLAYERS + 1][C_COUNT];     // palette index, -1 = server colour

new bool:g_bWasGround[MAX_PLAYERS + 1];
new bool:g_bWasLadder[MAX_PLAYERS + 1];
new bool:g_bSgs[MAX_PLAYERS + 1];
new bool:g_bAirborne[MAX_PLAYERS + 1];   // left the ground at least once this life
new bool:g_bFogLive[MAX_PLAYERS + 1];    // this ground touch is still a FOG sample
new g_iFog[MAX_PLAYERS + 1];
new g_iDuckPress[MAX_PLAYERS + 1];       // distinct duck presses on this ground touch
new g_iPrevBtn[MAX_PLAYERS + 1];
new Float:g_flPrevSpeed[MAX_PLAYERS + 1];
new Float:g_flPrevVelZ[MAX_PLAYERS + 1];
new Float:g_flPrevZ[MAX_PLAYERS + 1];       // origin height one frame ago
new Float:g_flLiftZ[MAX_PLAYERS + 1];       // how far the origin rose in the last frame
new bool:g_bWasDucking[MAX_PLAYERS + 1];
new bool:g_bDuckGround[MAX_PLAYERS + 1];   // duck key / duck hull seen during this ground touch
new Float:g_flLandSpeed[MAX_PLAYERS + 1];

new g_iKind[MAX_PLAYERS + 1];
new g_iRate[MAX_PLAYERS + 1];
new g_iLastFog[MAX_PLAYERS + 1];
new Float:g_flPre[MAX_PLAYERS + 1];
new Float:g_flDelta[MAX_PLAYERS + 1];     // post speed minus the previous jump's post speed
new Float:g_flLastPost[MAX_PLAYERS + 1];
new Float:g_flPost[MAX_PLAYERS + 1];
new Float:g_flShowUntil[MAX_PLAYERS + 1];
new Float:g_flNextDraw[MAX_PLAYERS + 1];

new g_iSpec[MAX_PLAYERS + 1];              // player this spectator watches (0 = none)
new g_iPrefogMenuId;

new Trie:g_tSaved;                         // authid -> saved settings line
new g_szFile[128];

public plugin_natives()
{
    register_library("hnsm_prefog");
    register_native("hnsm_pf_result_active", "Native_ResultActive");
}

public Native_ResultActive(plugin, params)
{
    #pragma unused plugin
    new viewer = get_param(1);
    new target = get_param(2);
    if (viewer < 1 || viewer > MaxClients || target < 1 || target > MaxClients)
        return 0;
    if (!g_bPreOn[viewer] || g_flPost[target] < 30.0)
        return 0;
    if (get_cvar_num("hnsm_hud4_busy"))
        return 0;
    return (get_gametime() <= g_flShowUntil[target] + 0.2) ? 1 : 0;
}

public plugin_init()
{
    register_plugin(PLUGIN_NAME, PLUGIN_VERSION, PLUGIN_AUTHOR);
    register_dictionary("hnsm.txt");

    g_pX        = register_cvar("hnsm_pf_x", "-1.0");
    g_pY        = register_cvar("hnsm_pf_y", "0.64");
    g_pSpeedX   = register_cvar("hnsm_pf_speed_x", "-1.0");
    g_pSpeedY   = register_cvar("hnsm_pf_speed_y", "0.78");
    g_pShow     = register_cvar("hnsm_pf_show", "1.0");
    g_pOver     = register_cvar("hnsm_pf_over", "300.0");
    // kept so old configs do not error; over-speed notice stays HUD-only
    register_cvar("hnsm_pf_over_chat", "0");
    g_pDefSpeed = register_cvar("hnsm_pf_default_speed", "1");
    g_pDefPre   = register_cvar("hnsm_pf_default_pre", "1");
    g_pSpeedCh  = register_cvar("hnsm_pf_speed_channel", "1");
    g_pResCh    = register_cvar("hnsm_pf_result_channel", "4");
    // shared busy flag: hnsm_match / main round stats own HUD channel 4 while they draw
    register_cvar("hnsm_hud4_busy", "0");

    for (new i = 0; i < C_COUNT; i++)
    {
        new nm[32], df[32];
        ColorCvarName(i, nm, charsmax(nm));
        ColorCvarDef(i, df, charsmax(df));
        g_pColor[i] = register_cvar(nm, df);
        hook_cvar_change(g_pColor[i], "OnCvarChange");
    }

    g_pThr[TH_BHOP] = register_cvar("hnsm_pf_bhop", "1 2 3");
    g_pThr[TH_DUCK] = register_cvar("hnsm_pf_duck", "2 3 4");
    g_pThr[TH_SGS]  = register_cvar("hnsm_pf_sgs",  "3 4 5");
    for (new i = 0; i < TH_COUNT; i++)
        hook_cvar_change(g_pThr[i], "OnCvarChange");

    register_clcmd("say /pf",           "Cmd_Menu");
    register_clcmd("say /pre",          "Cmd_Menu");
    register_clcmd("say /prefog",       "Cmd_Menu");
    register_clcmd("say_team /pf",      "Cmd_Menu");
    register_clcmd("say_team /pre",     "Cmd_Menu");
    register_clcmd("say /showpre",      "Cmd_TogglePre");
    register_clcmd("say_team /showpre", "Cmd_TogglePre");
    register_clcmd("say /showspeed",    "Cmd_ToggleSpeed");
    register_clcmd("say_team /showspeed", "Cmd_ToggleSpeed");
    register_clcmd("say /speed",        "Cmd_ToggleSpeed");
    register_clcmd("say_team /speed",   "Cmd_ToggleSpeed");
    g_iPrefogMenuId = register_menuid("HnsmPrefogMenu");
    register_menucmd(g_iPrefogMenuId, 1023, "PrefogMenuKey");

    RegisterHookChain(RG_PM_Move, "RG_PM_Move_Pre", false);
    set_task(0.25, "TaskSpectators", _, _, _, "b");

    g_tSaved = TrieCreate();
}

public plugin_cfg()
{
    ParseAllCvars();

    new dir[96];
    get_datadir(dir, charsmax(dir));
    format(dir, charsmax(dir), "%s/hnsm", dir);
    if (!dir_exists(dir))
        mkdir(dir);
    formatex(g_szFile, charsmax(g_szFile), "%s/prefog.txt", dir);

    LoadSaved();
}

public plugin_end()
{
    SaveAll();
    TrieDestroy(g_tSaved);
}

public OnCvarChange(pcvar, const oldv[], const newv[])
{
    // the cvar value is already updated when the callback runs next frame
    set_task(0.1, "Task_Reparse");
}

public Task_Reparse()
{
    ParseAllCvars();
}

// "R G B" | "#RRGGBB" | palette name
bool:ParseColor(const str[], out[3])
{
    new s[48];
    copy(s, charsmax(s), str);
    trim(s);

    if (!s[0])
        return false;

    if (s[0] == '#' && strlen(s) >= 7)
    {
        new h[3];
        for (new i = 0; i < 3; i++)
        {
            h[0] = s[1 + i * 2];
            h[1] = s[2 + i * 2];
            h[2] = 0;
            out[i] = clamp(strtol(h, _, 16), 0, 255);
        }
        return true;
    }

    if (isdigit(s[0]))
    {
        new r[8], g[8], b[8];
        if (parse(s, r, charsmax(r), g, charsmax(g), b, charsmax(b)) != 3)
            return false;

        out[0] = clamp(str_to_num(r), 0, 255);
        out[1] = clamp(str_to_num(g), 0, 255);
        out[2] = clamp(str_to_num(b), 0, 255);
        return true;
    }

    new pn[16];
    for (new i = 0; i < PAL_COUNT; i++)
    {
        PalName(i, pn, charsmax(pn));
        if (equali(s, pn))
        {
            PalRgb(i, out);
            return true;
        }
    }

    // a few aliases
    if (equali(s, "purple")) { out[0] = 200; out[1] = 80;  out[2] = 255; return true; }
    if (equali(s, "grey"))   { out[0] = 170; out[1] = 170; out[2] = 170; return true; }
    if (equali(s, "black"))  { out[0] = 0;   out[1] = 0;   out[2] = 0;   return true; }
    return false;
}

ParseAllCvars()
{
    new buf[48];
    for (new i = 0; i < C_COUNT; i++)
    {
        get_pcvar_string(g_pColor[i], buf, charsmax(buf));
        if (!ParseColor(buf, g_iSrvColor[i]))
        {
            ColorCvarDef(i, buf, charsmax(buf));
            ParseColor(buf, g_iSrvColor[i]);
        }
    }

    new a[8], b[8], c[8];
    for (new i = 0; i < TH_COUNT; i++)
    {
        get_pcvar_string(g_pThr[i], buf, charsmax(buf));
        if (parse(buf, a, charsmax(a), b, charsmax(b), c, charsmax(c)) != 3)
        {
            ThrDef(i, buf, charsmax(buf));
            parse(buf, a, charsmax(a), b, charsmax(b), c, charsmax(c));
        }

        g_iThr[i][0] = str_to_num(a);
        g_iThr[i][1] = str_to_num(b);
        g_iThr[i][2] = str_to_num(c);
    }
}

GetColor(viewer, slot, out[3])
{
    new p = g_iPick[viewer][slot];
    if (p >= 0 && p < PAL_COUNT)
    {
        PalRgb(p, out);
        return;
    }

    out[0] = g_iSrvColor[slot][0];
    out[1] = g_iSrvColor[slot][1];
    out[2] = g_iSrvColor[slot][2];
}

// ============================================================ player lifecycle
public client_connect(id)
{
    g_bSpeedOn[id] = bool:get_pcvar_num(g_pDefSpeed);
    g_bPreOn[id]   = bool:get_pcvar_num(g_pDefPre);
    g_iSpeedType[id] = ST_DEFAULT;
    for (new i = 0; i < C_COUNT; i++)
        g_iPick[id][i] = -1;

    ResetMove(id);
    g_iSpec[id] = 0;
    g_iSeenSerial[id] = 0;
    g_iSeenTarget[id] = 0;
}

public client_putinserver(id)
{
    LoadPlayer(id);
}

public client_disconnected(id)
{
    SavePlayer(id);
    ResetMove(id);
    g_iSpec[id] = 0;

    // nobody may keep watching a player who left
    for (new i = 1; i <= MaxClients; i++)
        if (g_iSpec[i] == id)
            g_iSpec[i] = 0;
}

ResetMove(id)
{
    g_bWasGround[id] = false;
    g_bWasLadder[id] = false;
    g_bSgs[id] = false;
    g_bAirborne[id] = false;
    g_bFogLive[id] = false;
    g_iFog[id] = 0;
    g_iDuckPress[id] = 0;
    g_iPrevBtn[id] = 0;
    g_flLandSpeed[id] = 0.0;
    g_flLastPost[id] = 0.0;
    g_flPrevSpeed[id] = 0.0;
    g_flPrevVelZ[id] = 0.0;
    g_flPrevZ[id] = 0.0;
    g_flLiftZ[id] = 0.0;
    g_bWasDucking[id] = false;
    g_bDuckGround[id] = false;
    g_flShowUntil[id] = 0.0;
    g_flNextDraw[id] = 0.0;
}

// ============================================================ movement
public RG_PM_Move_Pre(id)
{
    if (!is_user_connected(id))
        return HC_CONTINUE;

    if (!is_user_alive(id))
    {
        new mode = get_entvar(id, var_iuser1);
        if (mode == OBS_CHASE_LOCKED || mode == OBS_CHASE_FREE || mode == OBS_IN_EYE)
        {
            new t = get_member(id, m_hObserverTarget);
            g_iSpec[id] = (t >= 1 && t <= MaxClients && t != id && is_user_alive(t)) ? t : 0;
        }
        else
            g_iSpec[id] = 0;

        return HC_CONTINUE;
    }

    g_iSpec[id] = 0;

    new Float:vel[3];
    get_entvar(id, var_velocity, vel);
    new Float:speed = floatsqroot(vel[0] * vel[0] + vel[1] * vel[1]);

    new flags   = get_entvar(id, var_flags);
    new btn     = get_entvar(id, var_button);
    new bool:ladder = (get_entvar(id, var_movetype) == MOVETYPE_FLY);
    new bool:ground = bool:(flags & FL_ONGROUND) && !ladder;
    new bool:ducking = bool:(flags & FL_DUCKING);

    new Float:org[3];
    get_entvar(id, var_origin, org);
    g_flLiftZ[id] = org[2] - g_flPrevZ[id];

    if (ground)
    {
        if (!g_bWasGround[id])
        {
            // first frame back on the ground. Spawn-on-ground is not a landing,
            // so that stand is not a FOG sample (same as hns_movement_stats).
            g_iFog[id] = 0;
            g_iDuckPress[id] = 0;
            g_flLandSpeed[id] = speed;
            g_bSgs[id] = ducking;
            g_bFogLive[id] = g_bAirborne[id];
            g_bDuckGround[id] = ducking;
        }
        else if (g_bFogLive[id] && g_iFog[id] >= 10)
        {
            // Longer than a prestrafe. The result HUD will not keep this FOG,
            // and the next 小跳 / MCJ must not be graded from it.
            g_bFogLive[id] = false;
            g_iFog[id] = 0;
        }

        if (g_bFogLive[id])
            g_iFog[id]++;

        if ((btn & IN_DUCK) && !(g_iPrevBtn[id] & IN_DUCK))
            g_iDuckPress[id]++;

        if ((btn & IN_DUCK) || ducking)
            g_bDuckGround[id] = true;

        g_bAirborne[id] = false;
    }
    else if (g_bWasGround[id])
    {
        OnTakeOff(id, speed, btn, ducking, vel[2]);
        g_iFog[id] = 0;
        g_iDuckPress[id] = 0;
        g_bFogLive[id] = false;
        g_bAirborne[id] = true;
    }
    else if (!g_bWasLadder[id] && !ladder && vel[2] > 150.0 && g_flPrevVelZ[id] <= 150.0 && ((btn | g_iPrevBtn[id]) & IN_JUMP))
    {
        // the jump happened in the same frame as the landing, so the ground was never
        // seen: count it as one frame on the ground (landing speed = previous frame speed)
        g_iFog[id] = 1;
        g_bFogLive[id] = true;
        g_flLandSpeed[id] = g_flPrevSpeed[id];
        g_bSgs[id] = false;
        OnTakeOff(id, speed, btn, ducking, vel[2]);
        g_iFog[id] = 0;
        g_iDuckPress[id] = 0;
        g_bFogLive[id] = false;
        g_bAirborne[id] = true;
    }
    else if (g_bWasLadder[id] && !ladder)
    {
        Record(id, K_LADDER, R_VBAD, 0, 0.0, speed);
        g_bAirborne[id] = true;
    }
    else
    {
        g_bAirborne[id] = true;
    }

    g_bWasGround[id] = ground;
    g_bWasLadder[id] = ladder;
    g_iPrevBtn[id]   = btn;
    g_flPrevSpeed[id] = speed;
    g_flPrevVelZ[id]  = vel[2];
    g_flPrevZ[id]     = org[2];
    g_bWasDucking[id] = ducking;

    Draw(id, speed);
    return HC_CONTINUE;
}

OnTakeOff(id, Float:postSpeed, btn, bool:ducking, Float:velZ)
{
    new fog = g_iFog[id];
    new ducks = g_iDuckPress[id];
    new bool:live = g_bFogLive[id];
    new both = btn | g_iPrevBtn[id];

    // a strong upward speed also means a jump, even if the key press was missed
    new bool:jumped  = bool:(both & IN_JUMP) || velZ > 150.0;
    // duck jump (gstrafe): the duck key was held on the ground and is released,
    // the player stands up in mid air; the vertical speed is still 0 at that moment
    //
    // Wheel + keyboard duck makes the duck key flicker, so the key state alone is not
    // reliable: a clear rise of the origin in one frame (the hull changes size) while the
    // duck key was involved also counts.
    new bool:duckInvolved = bool:(both & IN_DUCK) || g_bWasDucking[id] || ducking || g_bDuckGround[id];
    new bool:duckTap = !jumped && ((!ducking && bool:(g_iPrevBtn[id] & IN_DUCK)) || (duckInvolved && g_flLiftZ[id] > 4.0));

    if (!jumped && !duckTap && ducks < 1)
        return;     // stepped off a ledge, nothing to show

    // Stood past a prestrafe, or never a real landing: speed stays up,
    // but this stand is not a FOG sample. 1 / 2 / 3+ duck presses are CJ / DCJ / MCJ.
    if (!live || fog < 1 || fog > 10)
    {
        new kind = K_JUMP;
        if (ducks >= 3)
            kind = K_MCJ;
        else if (ducks == 2)
            kind = K_DCJ;
        else if (ducks == 1)
            kind = K_CJ;
        else if (duckTap)
            kind = K_DUCK;

        Record(id, kind, R_VBAD, 0, g_flLandSpeed[id], postSpeed);
        return;
    }

    new kind = jumped ? TH_BHOP : (g_bSgs[id] ? TH_SGS : TH_DUCK);

    new rate = R_VBAD;
    for (new r = 0; r < 3; r++)
    {
        if (fog <= g_iThr[kind][r])
        {
            rate = r;
            break;
        }
    }

    Record(id, K_RATED, rate, fog, g_flLandSpeed[id], postSpeed);
}

Record(id, kind, rate, fog, Float:pre, Float:post)
{
    g_iKind[id] = kind;
    g_iRate[id] = rate;
    g_iLastFog[id] = fog;
    g_flPre[id] = pre;
    g_flPost[id] = post;
    g_flDelta[id] = post - (g_flLastPost[id] > 0.0 ? g_flLastPost[id] : pre);
    g_flLastPost[id] = post;
    g_flShowUntil[id] = get_gametime() + get_pcvar_float(g_pShow);
    g_iRecSerial[id]++;
    g_flNextDraw[id] = 0.0;
}

// ============================================================ HUD
public TaskSpectators()
{
    for (new i = 1; i <= MaxClients; i++)
    {
        if (!is_user_connected(i))
            continue;
        if (is_user_alive(i))
        {
            g_iSpec[i] = 0;
            continue;
        }

        new mode = get_entvar(i, var_iuser1);
        if (mode == OBS_CHASE_LOCKED || mode == OBS_CHASE_FREE || mode == OBS_IN_EYE)
        {
            new t = get_member(i, m_hObserverTarget);
            g_iSpec[i] = (t >= 1 && t <= MaxClients && t != i && is_user_alive(t)) ? t : 0;
        }
        else
            g_iSpec[i] = 0;
    }
}

Draw(id, Float:speed)
{
    new Float:now = get_gametime();
    if (now < g_flNextDraw[id])
        return;

    g_flNextDraw[id] = now + 0.05;

    for (new v = 1; v <= MaxClients; v++)
    {
        if (v != id && g_iSpec[v] != id)
            continue;

        if (!is_user_connected(v))
            continue;

        ShowTo(v, id, now, speed);
    }
}

ClampChannel(pcvar, fallback)
{
    new ch = get_pcvar_num(pcvar);
    if (ch < 1 || ch > 4)
        ch = fallback;
    return ch;
}

ClearHudChannel(viewer, channel)
{
    if (!is_user_connected(viewer))
        return;
    set_hudmessage(255, 255, 255, -1.0, 0.78, 0, 0.0, 0.01, 0.0, 0.0, channel);
    show_hudmessage(viewer, " ");
}

ShowTo(viewer, target, Float:now, Float:speed)
{
    new bool:showRes = (g_bPreOn[viewer] && now <= g_flShowUntil[target] && g_flPost[target] >= 30.0
        && !get_cvar_num("hnsm_hud4_busy"));

    if (showRes && (g_iSeenTarget[viewer] != target || g_iSeenSerial[viewer] != g_iRecSerial[target]))
    {
        ShowResult(viewer, target);
        g_iSeenTarget[viewer] = target;
        g_iSeenSerial[viewer] = g_iRecSerial[target];
    }

    ShowSpeedTo(viewer, speed);
}

// --- result of the last take-off (one message per jump, not redrawn every frame)
//     Very Bad 227.62(-19.7)
//     FOG:5 (267.79)
//  or Your prestrafe 303.22(+71.3) is too high(300.0)
// Speed is drawn separately so CJ / MCJ / ground prestrafe still show a number.
ShowResult(viewer, target)
{
    new Float:x = get_pcvar_float(g_pX);
    new Float:y = get_pcvar_float(g_pY);
    new col[3];
    new rate = g_iRate[target];
    new kind = g_iKind[target];
    new slot = (rate == R_PERFECT) ? C_PERFECT : (rate == R_GOOD) ? C_GOOD : (rate == R_BAD) ? C_BAD : C_VBAD;

    new msg[128], word[12], sign[2];
    new Float:delta = g_flDelta[target];
    sign[0] = (delta >= 0.0) ? '+' : 0;

    if (kind == K_RATED)
        RateWord(rate, word, charsmax(word));
    else if (kind == K_MCJ)
        copy(word, charsmax(word), "MCJ");
    else if (kind == K_DCJ)
        copy(word, charsmax(word), "DCJ");
    else if (kind == K_CJ)
        copy(word, charsmax(word), "CJ");
    else if (kind == K_DUCK)
        copy(word, charsmax(word), "Duck");
    else if (kind == K_LADDER)
        copy(word, charsmax(word), "Ladder");
    else
        copy(word, charsmax(word), "Jump");

    new Float:over = get_pcvar_float(g_pOver);
    new line1[80];
    if (over > 0.0 && g_flPost[target] > over)
        formatex(line1, charsmax(line1), "Your prestrafe %.2f(%s%.1f) is too high(%.1f)", g_flPost[target], sign, delta, over);
    else
        formatex(line1, charsmax(line1), "%s %.2f(%s%.1f)", word, g_flPost[target], sign, delta);

    // No FOG line once the sample was dropped (CJ / MCJ / long stand / ladder).
    if (kind == K_LADDER || g_iLastFog[target] < 1 || g_iLastFog[target] > 10)
        copy(msg, charsmax(msg), line1);
    else
        formatex(msg, charsmax(msg), "%s^nFOG:%d (%.2f)", line1, g_iLastFog[target], g_flPre[target]);

    new Float:hold = get_pcvar_float(g_pShow) + 0.2;
    if (hold < 0.5)
        hold = 0.5;

    // un-rated take-offs use the speed colour so they are not mistaken for a rating
    GetColor(viewer, kind == K_RATED ? slot : C_SPEED, col);
    set_hudmessage(col[0], col[1], col[2], x, y, 0, 0.0, hold, 0.0, 0.0, ClampChannel(g_pResCh, 4));
    show_hudmessage(viewer, "%s", msg);
}

ShowSpeedTo(viewer, Float:speed)
{
    if (!g_bSpeedOn[viewer])
        return;

    new col[3];
    GetColor(viewer, C_SPEED, col);

    new Float:x = get_pcvar_float(g_pSpeedX);
    new Float:y = get_pcvar_float(g_pSpeedY);
    new type = g_iSpeedType[viewer];
    new text[16];

    if (type == ST_NUMBER)
        formatex(text, charsmax(text), "%d", floatround(speed, floatround_floor));
    else
        formatex(text, charsmax(text), "%.2f", speed);

    // ST_QUAKE = DHUD like uq_jumpstats speedtype; otherwise HUD like prefog.sma
    if (type == ST_QUAKE)
    {
        set_dhudmessage(col[0], col[1], col[2], x, y, 0, 0.0, 0.15, 0.0, 0.0);
        show_dhudmessage(viewer, "%s", text);
        return;
    }

    set_hudmessage(col[0], col[1], col[2], x, y, 0, 0.0, 0.5, 0.0, 0.0, ClampChannel(g_pSpeedCh, 1));
    show_hudmessage(viewer, "%s", text);
}

// ============================================================ menu
public Cmd_Menu(id)
{
    ShowMenu(id);
    return PLUGIN_HANDLED;
}

public Cmd_TogglePre(id)
{
    g_bPreOn[id] = !g_bPreOn[id];
    g_iSeenSerial[id] = 0;
    if (!g_bPreOn[id])
        ClearHudChannel(id, ClampChannel(g_pResCh, 4));
    client_print_color(id, print_team_default, "^4[PF]^1 PreFog: ^3%s", g_bPreOn[id] ? "on" : "off");
    SavePlayer(id);
    return PLUGIN_HANDLED;
}

public Cmd_ToggleSpeed(id)
{
    g_bSpeedOn[id] = !g_bSpeedOn[id];
    if (!g_bSpeedOn[id])
        ClearHudChannel(id, ClampChannel(g_pSpeedCh, 1));
    client_print_color(id, print_team_default, "^4[PF]^1 Speed: ^3%s", g_bSpeedOn[id] ? "on" : "off");
    SavePlayer(id);
    return PLUGIN_HANDLED;
}

ShowMenu(id)
{
    if (!is_user_connected(id))
        return;
    static buf[768];
    new lb[24], pn[24], st[24], n;
    n = formatex(buf, charsmax(buf), "\r%L^n", id, "PF_MENU_TITLE");
    if (!LookupLangKey(st, charsmax(st), g_bPreOn[id] ? "TM_ON" : "TM_OFF", id) || !st[0])
        copy(st, charsmax(st), g_bPreOn[id] ? "ON" : "OFF");
    n += formatex(buf[n], charsmax(buf) - n, "\r1. \w%L \y[%s]^n", id, "PF_MENU_SHOW", st);

    for (new i = 0; i < C_COUNT; i++)
    {
        new p = g_iPick[id][i];
        ColorLabel(id, i, lb, charsmax(lb));
        if (p >= 0)
            PalName(p, pn, charsmax(pn));
        else
            copy(pn, charsmax(pn), "server default");
        n += formatex(buf[n], charsmax(buf) - n, "\r%d. \w%L \y[%s]^n", i + 2, id, "PF_MENU_COLOR", lb, pn);
        if (i == 1)
            n += formatex(buf[n], charsmax(buf) - n, "\w────────────^n");
    }

    n += formatex(buf[n], charsmax(buf) - n, "\w────────────^n");
    n += formatex(buf[n], charsmax(buf) - n, "\r7. \w%L^n", id, "PF_MENU_RESET");
    n += formatex(buf[n], charsmax(buf) - n, "\w────────────^n");
    n += formatex(buf[n], charsmax(buf) - n, "\r0. \w%L^n", id, "COMMON_CLOSE");
    show_menu(id, MENU_KEY_1|MENU_KEY_2|MENU_KEY_3|MENU_KEY_4|MENU_KEY_5|MENU_KEY_6|MENU_KEY_7|MENU_KEY_0, buf, -1, "HnsmPrefogMenu");
}

public PrefogMenuKey(id, key)
{
    if (!is_user_connected(id) || key == 9)
        return PLUGIN_HANDLED;

    switch (key)
    {
        case 0:
        {
            g_bPreOn[id] = !g_bPreOn[id];
            g_iSeenSerial[id] = 0;
            if (!g_bPreOn[id])
                ClearHudChannel(id, ClampChannel(g_pResCh, 4));
        }
        case 1, 2, 3, 4, 5:
        {
            new slot = key - 1;
            new p = g_iPick[id][slot] + 1;
            g_iPick[id][slot] = (p >= PAL_COUNT) ? -1 : p;
        }
        case 6:
        {
            for (new i = 0; i < C_COUNT; i++)
                g_iPick[id][i] = -1;
        }
    }

    SavePlayer(id);
    ShowMenu(id);
    return PLUGIN_HANDLED;
}

// ============================================================ saved settings
// file line: authid|speed pre type c0 c1 c2 c3 c4 c5
bool:GetKey(id, key[], len)
{
    if (is_user_bot(id) || is_user_hltv(id))
        return false;

    get_user_authid(id, key, len);
    return (containi(key, "STEAM_") == 0 || containi(key, "VALVE_") == 0) && containi(key, "PENDING") == -1;
}

SavePlayer(id)
{
    new key[34];
    if (!is_user_connected(id) || !GetKey(id, key, charsmax(key)))
        return;

    new val[96];
    formatex(val, charsmax(val), "%d %d %d %d %d %d %d %d",
        g_bSpeedOn[id], g_bPreOn[id], g_iSpeedType[id],
        g_iPick[id][0], g_iPick[id][1], g_iPick[id][2], g_iPick[id][3], g_iPick[id][4]);
    TrieSetString(g_tSaved, key, val);
}

LoadPlayer(id)
{
    new key[34], val[96];
    if (!GetKey(id, key, charsmax(key)) || !TrieGetString(g_tSaved, key, val, charsmax(val)))
        return;

    new tok[8][8];
    if (parse(val, tok[0], 7, tok[1], 7, tok[2], 7, tok[3], 7, tok[4], 7, tok[5], 7, tok[6], 7, tok[7], 7) != 8)
        return;

    g_bSpeedOn[id]   = bool:str_to_num(tok[0]);
    g_bPreOn[id]     = bool:str_to_num(tok[1]);
    g_iSpeedType[id] = clamp(str_to_num(tok[2]), 0, ST_COUNT - 1);
    for (new i = 0; i < C_COUNT; i++)
        g_iPick[id][i] = clamp(str_to_num(tok[3 + i]), -1, PAL_COUNT - 1);
}

LoadSaved()
{
    new f = fopen(g_szFile, "rt");
    if (!f)
        return;

    new line[160], key[34], val[96];
    while (!feof(f))
    {
        fgets(f, line, charsmax(line));
        trim(line);
        if (!line[0])
            continue;

        new sep = contain(line, "|");
        if (sep <= 0)
            continue;

        copy(key, min(sep, charsmax(key)), line);
        copy(val, charsmax(val), line[sep + 1]);
        TrieSetString(g_tSaved, key, val);
    }
    fclose(f);
}

SaveAll()
{
    for (new i = 1; i <= MaxClients; i++)
        SavePlayer(i);

    if (!g_szFile[0])
        return;

    new f = fopen(g_szFile, "wt");
    if (!f)
        return;

    // walk the trie through a snapshot
    new Snapshot:snap = TrieSnapshotCreate(g_tSaved);
    new n = TrieSnapshotLength(snap);
    new key[34], val[96];
    for (new i = 0; i < n; i++)
    {
        TrieSnapshotGetKey(snap, i, key, charsmax(key));
        if (TrieGetString(g_tSaved, key, val, charsmax(val)))
            fprintf(f, "%s|%s^n", key, val);
    }
    TrieSnapshotDestroy(snap);
    fclose(f);
}
