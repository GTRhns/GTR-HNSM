/* ============================================================================
 *  HNSM Watcher - mix ban
 *
 *  Full watcher   : admin flag hnsm_fullwatcher_flag (default "d") or RCON.
 *                   Only a full watcher can ban from mixes.
 *
 *  /mixban      full watcher: ban a player from mixes (30 min / 2 h / 1 day / permanent)
 *  /unmixban    full watcher: lift the ban of a connected player
 * ========================================================================== */

#include <amxmodx>
#include <amxmisc>
#include <hnsm>

#define PLUGIN_NAME     "HNSM Watcher"
#define PLUGIN_AUTHOR   "HNSM"

#define MB_SCREEN_PLAYER    0
#define MB_SCREEN_TIME      1
#define MB_SCREEN_UNBAN     2

new g_pFullFlag;

new g_iBanTarget[MAX_PLAYERS + 1];      // target chosen in the ban menu, per admin
new g_iMbMenuId;
new g_iMbScreen[MAX_PLAYERS + 1];
new g_iMbPage[MAX_PLAYERS + 1];

public plugin_init()
{
    register_plugin(PLUGIN_NAME, HNSM_VERSION, PLUGIN_AUTHOR);
    register_dictionary("hnsm.txt");

    g_pFullFlag = register_cvar("hnsm_fullwatcher_flag", "d");

    register_clcmd("say /mixban",        "Cmd_MixBan");
    register_clcmd("say /unmixban",      "Cmd_UnMixBan");
    g_iMbMenuId = register_menuid("HnsmMixBanMenu");
    register_menucmd(g_iMbMenuId, 1023, "MixBanKey");
}

bool:IsFullWatcher(id)
{
    if (hnsm_is_admin(id))
        return true;
    new flags[16];
    get_pcvar_string(g_pFullFlag, flags, charsmax(flags));
    new bits = read_flags(flags);
    new uf = get_user_flags(id);
    return bool:((uf & ADMIN_RCON) || (bits && (uf & bits)));
}

bool:CheckFull(id)
{
    if (IsFullWatcher(id))
        return true;
    hnsm_say(id, "NO_ACCESS");
    return false;
}

// ============================================================ candidate lists
CountBanCandidates()
{
    new n = 0;
    for (new i = 1; i <= MaxClients; i++)
    {
        if (!is_user_connected(i) || is_user_bot(i) || is_user_hltv(i) || hnsm_is_banned(i))
            continue;
        n++;
    }
    return n;
}

FillBanCandidates(ids[], max)
{
    new n = 0;
    for (new i = 1; i <= MaxClients && n < max; i++)
    {
        if (!is_user_connected(i) || is_user_bot(i) || is_user_hltv(i) || hnsm_is_banned(i))
            continue;
        ids[n++] = i;
    }
    return n;
}

CountUnbanCandidates()
{
    new n = 0;
    for (new i = 1; i <= MaxClients; i++)
    {
        if (is_user_connected(i) && !is_user_hltv(i) && hnsm_is_banned(i))
            n++;
    }
    return n;
}

FillUnbanCandidates(ids[], max)
{
    new n = 0;
    for (new i = 1; i <= MaxClients && n < max; i++)
    {
        if (is_user_connected(i) && !is_user_hltv(i) && hnsm_is_banned(i))
            ids[n++] = i;
    }
    return n;
}

// ============================================================ menus
public Cmd_MixBan(id)
{
    if (!CheckFull(id))
        return PLUGIN_HANDLED;

    if (!CountBanCandidates())
    {
        hnsm_say(id, "MB_NO_TARGETS");
        return PLUGIN_HANDLED;
    }

    g_iMbScreen[id] = MB_SCREEN_PLAYER;
    g_iMbPage[id] = 0;
    ShowBanPlayerMenu(id);
    return PLUGIN_HANDLED;
}

ShowBanPlayerMenu(id)
{
    new ids[33], count = FillBanCandidates(ids, charsmax(ids));
    if (!count)
    {
        hnsm_say(id, "MB_NO_TARGETS");
        return;
    }

    new pages = (count + 6) / 7;
    new p = g_iMbPage[id];
    if (p < 0)
        p = 0;
    if (p >= pages)
        p = pages - 1;
    g_iMbPage[id] = p;

    new buf[1024], name[32], n, keys = MENU_KEY_0;
    if (pages > 1)
        n = formatex(buf, charsmax(buf), "\r%L \w[%d/%d]^n", id, "MB_LIST_TITLE", p + 1, pages);
    else
        n = formatex(buf, charsmax(buf), "\r%L^n", id, "MB_LIST_TITLE");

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
    show_menu(id, keys, buf, -1, "HnsmMixBanMenu");
}

ShowBanTimeMenu(id)
{
    new target = g_iBanTarget[id];
    if (!is_user_connected(target))
    {
        g_iMbScreen[id] = MB_SCREEN_PLAYER;
        ShowBanPlayerMenu(id);
        return;
    }

    new name[32], buf[768], n;
    get_user_name(target, name, charsmax(name));
    n = formatex(buf, charsmax(buf), "\r%L^n", id, "MB_TIME_TITLE");
    n += formatex(buf[n], charsmax(buf) - n, "\w%L \y[%s]^n", id, "MB_TARGET", name);
    n += formatex(buf[n], charsmax(buf) - n, "\r1. \w%L^n", id, "MB_TIME_30M");
    n += formatex(buf[n], charsmax(buf) - n, "\r2. \w%L^n", id, "MB_TIME_2H");
    n += formatex(buf[n], charsmax(buf) - n, "\r3. \w%L^n", id, "MB_TIME_1D");
    n += formatex(buf[n], charsmax(buf) - n, "\w────────────^n");
    n += formatex(buf[n], charsmax(buf) - n, "\r4. \r%L^n", id, "MB_TIME_PERM");
    n += formatex(buf[n], charsmax(buf) - n, "\w────────────^n");
    n += formatex(buf[n], charsmax(buf) - n, "\r0. \w%L^n", id, "LANG_BACK");
    show_menu(id, MENU_KEY_1|MENU_KEY_2|MENU_KEY_3|MENU_KEY_4|MENU_KEY_0, buf, -1, "HnsmMixBanMenu");
}

public Cmd_UnMixBan(id)
{
    if (!CheckFull(id))
        return PLUGIN_HANDLED;

    if (!CountUnbanCandidates())
    {
        hnsm_say(id, "NO_BANNED");
        return PLUGIN_HANDLED;
    }

    g_iMbScreen[id] = MB_SCREEN_UNBAN;
    g_iMbPage[id] = 0;
    ShowUnbanMenu(id);
    return PLUGIN_HANDLED;
}

ShowUnbanMenu(id)
{
    new ids[33], count = FillUnbanCandidates(ids, charsmax(ids));
    if (!count)
    {
        hnsm_say(id, "NO_BANNED");
        return;
    }

    new pages = (count + 6) / 7;
    new p = g_iMbPage[id];
    if (p < 0)
        p = 0;
    if (p >= pages)
        p = pages - 1;
    g_iMbPage[id] = p;

    new buf[1024], name[32], n, keys = MENU_KEY_0;
    if (pages > 1)
        n = formatex(buf, charsmax(buf), "\r%L \w[%d/%d]^n", id, "MB_UNBAN_TITLE", p + 1, pages);
    else
        n = formatex(buf, charsmax(buf), "\r%L^n", id, "MB_UNBAN_TITLE");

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
    show_menu(id, keys, buf, -1, "HnsmMixBanMenu");
}

public MixBanKey(id, key)
{
    if (!is_user_connected(id))
        return PLUGIN_HANDLED;

    if (g_iMbScreen[id] == MB_SCREEN_TIME)
    {
        BanTimeKey(id, key);
        return PLUGIN_HANDLED;
    }
    if (g_iMbScreen[id] == MB_SCREEN_UNBAN)
    {
        UnbanMenuKey(id, key);
        return PLUGIN_HANDLED;
    }

    if (key == 9)
        return PLUGIN_HANDLED;
    if (!IsFullWatcher(id))
    {
        hnsm_say(id, "NO_ACCESS");
        return PLUGIN_HANDLED;
    }
    if (key == 7)
    {
        g_iMbPage[id]--;
        ShowBanPlayerMenu(id);
        return PLUGIN_HANDLED;
    }
    if (key == 8)
    {
        g_iMbPage[id]++;
        ShowBanPlayerMenu(id);
        return PLUGIN_HANDLED;
    }
    if (key < 0 || key > 6)
        return PLUGIN_HANDLED;

    new ids[33], count = FillBanCandidates(ids, charsmax(ids));
    new idx = g_iMbPage[id] * 7 + key;
    if (idx < 0 || idx >= count)
    {
        ShowBanPlayerMenu(id);
        return PLUGIN_HANDLED;
    }
    new target = ids[idx];
    if (!is_user_connected(target) || hnsm_is_banned(target))
    {
        ShowBanPlayerMenu(id);
        return PLUGIN_HANDLED;
    }
    g_iBanTarget[id] = target;
    g_iMbScreen[id] = MB_SCREEN_TIME;
    ShowBanTimeMenu(id);
    return PLUGIN_HANDLED;
}

BanTimeKey(id, key)
{
    if (key == 9)
    {
        g_iMbScreen[id] = MB_SCREEN_PLAYER;
        ShowBanPlayerMenu(id);
        return;
    }
    if (!IsFullWatcher(id))
    {
        hnsm_say(id, "NO_ACCESS");
        return;
    }
    if (key < 0 || key > 3)
        return;

    new target = g_iBanTarget[id];
    if (!is_user_connected(target))
    {
        g_iMbScreen[id] = MB_SCREEN_PLAYER;
        ShowBanPlayerMenu(id);
        return;
    }

    new minutes = (key == 0) ? 30 : (key == 1) ? 120 : (key == 2) ? 1440 : 0;
    hnsm_set_banned(target, true, minutes);

    new name[32], tm[24];
    get_user_name(target, name, charsmax(name));
    if (minutes == 0)
        copy(tm, charsmax(tm), "permanent");
    else
        formatex(tm, charsmax(tm), "%d min", minutes);
    hnsm_say(0, "MIXBAN_DONE", name, tm);
    g_iMbScreen[id] = MB_SCREEN_PLAYER;
}

UnbanMenuKey(id, key)
{
    if (key == 9)
        return;
    if (!IsFullWatcher(id))
    {
        hnsm_say(id, "NO_ACCESS");
        return;
    }
    if (key == 7)
    {
        g_iMbPage[id]--;
        ShowUnbanMenu(id);
        return;
    }
    if (key == 8)
    {
        g_iMbPage[id]++;
        ShowUnbanMenu(id);
        return;
    }
    if (key < 0 || key > 6)
        return;

    new ids[33], count = FillUnbanCandidates(ids, charsmax(ids));
    new idx = g_iMbPage[id] * 7 + key;
    if (idx >= 0 && idx < count)
    {
        new target = ids[idx];
        if (is_user_connected(target) && hnsm_is_banned(target))
        {
            hnsm_set_banned(target, false);
            new name[32];
            get_user_name(target, name, charsmax(name));
            hnsm_say(0, "MIXBAN_LIFTED", name);
        }
    }
    ShowUnbanMenu(id);
}
