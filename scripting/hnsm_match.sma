#pragma dynamic 32768
#include <amxmodx>
#include <amxmisc>
#include <cstrike>
//#include <dhudmessage>
#include <hamsandwich>
#include <fun>
#include <engine>
#include <colorchat>
#tryinclude <fakemeta_util>

#if !defined _fakemeta_util_included
        #assert Fakemeta Utilities function library required! Read the below instructions:   \
                1. Download it at forums.alliedmods.net/showthread.php?t=28284   \
                2. Put it into amxmodx/scripting/include/ folder   \
                3. Compile this plugin locally, details: wiki.amxmodx.org/index.php/Compiling_Plugins_%28AMX_Mod_X%29   \
                4. Install compiled plugin, details: wiki.amxmodx.org/index.php/Configuring_AMX_Mod_X#Installing
#endif

#include <fakemeta>
#include <reapi>
#include <sqlx>
#include <string>
#include <hns_gc>

#define HNSM_CORE_PLUGIN
#include <hnsm>

native hns_skin_open(id);

#define PLUGIN 	"HNS Match"
#define VERSION "2.0"
#define AUTHOR 	"Linna"
#define HUDCHANNEL 4

#define SCOREATTRIB_VIP  (1 << 2)
#define BIT_BUYZONE (1<<0)
#define CS_GET_USER_MAPZONES(%1) get_pdata_int(%1, OFFSET, OFFSET_LINUX_DIFF)
#define CS_SET_USER_MAPZONES(%1,%2) set_pdata_int(%1, OFFSET, %2, OFFSET_LINUX_DIFF)
#define OFFSET_32BIT 235
#define OFFSET_64BIT 268
#define OFFSET_LINUX_DIFF 5
//#define PROCESSOR_TYPE 0
#if !defined PROCESSOR_TYPE // is automatic 32/64bit processor detection?
	#if cellbits == 32 // is the size of a cell 32 bits?
		// then considering processor as 32 bit
		#define OFFSET OFFSET_32BIT
	#else // in other case considering the size of a cell as 64 bits
		// and then considering processor as 64 bit
		#define OFFSET OFFSET_64BIT
	#endif
#else // processor type is specified by PROCESSOR_TYPE define
	#if PROCESSOR_TYPE == 0 // 32bit processor defined
		#define OFFSET OFFSET_32BIT
	#else // considering that defined 64bit processor
		#define OFFSET OFFSET_64BIT
	#endif
#endif

new prefix[33];

new gCvarPrefix;
new gCvarEnabled;
new gCvarGameName;
new gCvarSkyName;
new gCvarLights;
new gCvarVoice;
new gCvarTimer;
new gCvarSwitch;
new gCvarSlash;
new gCvarFootsteps;
new gCvarNoFlash;
new gCvarRemoveWeapons;
new gCvarRemoveObjects;
new gCvarBlockKill;
new gCvarBlockChooseTeam;
new gCvarHudColor;
new gCvarHudPosition;
new gCvarFadeColor;
new gCvarHidersKnife;
new gCvarHidersArmor;
new gCvarHidersFlashbangs;
new gCvarHidersSmokegrenade;
new gCvarHidersHegrenade;
new gCvarSeekersArmor;
new gCvarSeekersFlashbangs;
new gCvarSeekersSmokegrenade;
new gCvarSeekersHegrenade;
new gCvarMsgTimer;
new gCvarMsgTimesUp;
new gCvarMsgHiders;
new gCvarMsgSeekers;
new gCvarMsgSwitch;
new gCvarHookSound;
new gCvarHookSpeed;
new gCvarWinCount;

new gTimer;
new gHostage;
new gBuyzone;
new gFakeEnt;
new gRound;
new Float:g_flHudBusyUntil = 0.0;
new gMaxPlayers;
new gSwitch;
new gSlash;
new g_Timer = 30;
new g_WinCount;

new gMsgSendAudio;
new gMsgHudTextArgs;
new gMsgTextMsg;
new gMsgStatusIcon;
new gMsgScreenFade;

enum {TA_T, TA_CT, TA_SIZE}

new const gIconC4[] = "c4";
new const gWeaponC4[] 	= "weapon_c4";
new const gSpawnedWithBomb[] = "triggered ^"Spawned_With_The_Bomb^"";
new const gHaveBomb[] = "#Hint_you_have_the_bomb";
new const gHostagesRescued[] = "#Hostages_Not_Rescued";
new const gTeamNames[TA_SIZE][] = {"TERRORIST", "CT"};
new const gCounterSounds[][] = {"zero","one","two","three","four","five","", "", "", "", "","", "", "", "", "", "", "", "", "", "", "", "", "", "", "", "", "", "", "", ""}
new const gEntityClassNames[][] = {"func_vip_safetyzone", "func_escapezone", "hostage_entity", "monster_scientist", "func_bomb_target", "info_bomb_target"}

new Float:gBuyzoneMin[3] = {-8192.0, -8192.0, -8192.0}
new Float:gBuyzoneMax[3] = {-8191.0, -8191.0, -8191.0}
new Float:gHostageOrigin[3] = {0.0, 0.0, -55000.0}
new Float:gHostageMin[3] = {-1.0, -1.0, -1.0}
new Float:gHostageMax[3] = {1.0, 1.0, 1.0}

new bool:gFirstspawn[33];
new bool:gIsConnected[33];
new bool:gRestartAttempt[33];
new bool:gAllowSlash;
new bool:Match_stats = false;
new bool:Match_stats_bp = false;
new bool:Match_fun = true;
new bool:Match_record = false;

new g_iRoster[33];
new g_iSideMap[3];
new bool:g_bPhaseLive;
new bool:g_bPaused;
new g_iPauseTimer;
new g_iAlltalkBefore;
new bool:g_bRestarting;
new bool:g_bMixClosed;
new g_iMatchRound;
new g_iRoundElapsed;
new g_fwdState, g_fwdRoundStart, g_fwdRoundEnd, g_fwdMatchEnd;
new g_szBanAuth[32][40];
new g_iBanExp[32];

#define SG_CLOSED      0
#define SG_OPEN        1
#define SG_LOCKED      2
#define SG_MAX         16
#define SG_ID_LEN      40
#define SG_TASK_TIMER  4100
#define SG_TASK_MAPWAIT 4102

new g_eSgState;
new g_iSgCount;
new g_iSgTeam[SG_MAX];
new g_szSgId[SG_MAX][SG_ID_LEN];
new g_szSgPlayerId[33][SG_ID_LEN];
new bool:g_bSgMatch;
new g_iSgKind;
new g_iKindPool;
new Trie:g_tSgPts;
new Handle:g_hSgSql = Empty_Handle;
new g_szSgKeyPrefix[16];
new bool:g_bSgKeyInit;
new g_iSgSqlRetries;
new g_iHnsmLang[33];
new bool:g_bHnsmLangQueried[33];
new bool:g_bSgLaunchPending;
new g_iSgLaunchKind;
new g_szSgLaunchMap[32];
new g_iSgMapWaitLeft;
new g_iSgExpected;
new g_szSgMapNext[32];
new bool:g_bSgMapRandom;

new g_iHookWallOrigin[33][3];
new hookorigin[33][3];
new Sbeam = 0;

new gChecks[33]
new gGoChecks[33]
new bool:gCheckpoint[33]
new gCheckpointPos[33][3]
new gLastCheckpointPos[33][3]
new iCountdown;
new Match_HP_CT = 100;
new Match_armor_CT = 100;
new Match_HP_T = 100;
new Match_armor_T = 100;
new Match_Team1_Name;	//CT
new Match_Team2_Name;	//T
new gCountCTScore = 0;
new gCountTScore = 0;
new team1_name[32];
new team2_name[32];

#define MIN_AFK_TIME 10
#define TASK_HOOK 1000

new g_oldangles[33][3];
new Float:g_afktime[33];
new bool:g_spawned[33] = {true, ...};
new bool:afk_stats[33];
new bool:g_bKindAfkKicked[33];
new g_msgBarTime;

stock HnsmClearObserverState(id)
{
	set_entvar(id, var_iuser1, OBS_NONE);
	set_entvar(id, var_iuser2, 0);
	set_member(id, m_afPhysicsFlags, get_member(id, m_afPhysicsFlags) & ~PFLAG_OBSERVER);
	set_entvar(id, var_movetype, MOVETYPE_WALK);
	set_entvar(id, var_solid, SOLID_SLIDEBOX);
	set_entvar(id, var_deadflag, DEAD_NO);
	set_entvar(id, var_takedamage, DAMAGE_AIM);
	set_entvar(id, var_effects, get_entvar(id, var_effects) & ~EF_NODRAW);
	set_member(id, m_iJoiningState, JOINED);
	set_member(id, m_iHideHUD, get_member(id, m_iHideHUD) & ~(HIDEHUD_WEAPONS | HIDEHUD_HEALTH));
	set_view(id, CAMERA_NONE);
}

stock HnsmSetSpectator(id, bool:bKill = true)
{
	if (id < 1 || id > gMaxPlayers || !is_user_connected(id) || is_user_connecting(id) || is_user_hltv(id))
		return;
	if (bKill && is_user_alive(id))
		user_silentkill(id);
	if (cs_get_user_team(id) != CS_TEAM_SPECTATOR)
		cs_set_user_team(id, CS_TEAM_SPECTATOR);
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

stock HnsmForceTeam(id, CsTeams:team, bool:bRespawn = true)
{
	if (id < 1 || id > gMaxPlayers || !is_user_connected(id) || is_user_connecting(id) || is_user_hltv(id))
		return;
	if (team != CS_TEAM_T && team != CS_TEAM_CT)
		return;

	new bool:was_alive = bool:is_user_alive(id);
	HnsmClearObserverState(id);
	if (cs_get_user_team(id) != team)
		cs_set_user_team(id, team);
	HnsmClearObserverState(id);
	set_pev(id, pev_flags, pev(id, pev_flags) & ~FL_FROZEN);
	if (!bRespawn)
	{
		set_view(id, CAMERA_NONE);
		return;
	}
	if (!was_alive)
		spawn(id);
	else
		rg_round_respawn(id);
	if (!is_user_alive(id))
	{
		HnsmClearObserverState(id);
		spawn(id);
	}
	HnsmClearObserverState(id);
	set_view(id, CAMERA_NONE);
}

stock HnsmGuardPlayerState(id)
{
	if (id < 1 || id > gMaxPlayers || !is_user_connected(id) || is_user_connecting(id) || is_user_hltv(id) || is_user_bot(id))
		return;

	new CsTeams:team = cs_get_user_team(id);
	if (team == CS_TEAM_SPECTATOR)
	{
		if (is_user_alive(id))
		{
			HnsmSetSpectator(id);
			return;
		}
		if (!(get_member(id, m_afPhysicsFlags) & PFLAG_OBSERVER) || get_entvar(id, var_iuser1) == OBS_NONE)
		{
			set_member(id, m_afPhysicsFlags, get_member(id, m_afPhysicsFlags) | PFLAG_OBSERVER);
			set_entvar(id, var_solid, SOLID_NOT);
			set_entvar(id, var_movetype, MOVETYPE_NOCLIP);
			set_entvar(id, var_effects, get_entvar(id, var_effects) | EF_NODRAW);
			set_entvar(id, var_deadflag, DEAD_DEAD);
			set_entvar(id, var_takedamage, DAMAGE_NO);
			set_entvar(id, var_iuser1, OBS_ROAMING);
			set_entvar(id, var_iuser2, 0);
			set_member(id, m_iHideHUD, get_member(id, m_iHideHUD) | HIDEHUD_WEAPONS | HIDEHUD_HEALTH);
			rg_set_observer_mode(id, OBS_ROAMING);
		}
	}
	else if (is_user_alive(id))
	{
		if ((get_member(id, m_afPhysicsFlags) & PFLAG_OBSERVER) || get_entvar(id, var_iuser1) != OBS_NONE
			|| (get_entvar(id, var_effects) & EF_NODRAW) || get_entvar(id, var_deadflag) != DEAD_NO
			|| (get_member(id, m_iHideHUD) & (HIDEHUD_WEAPONS | HIDEHUD_HEALTH)))
			HnsmClearObserverState(id);
	}
}

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR)
	register_dictionary("hnsm.txt");
	register_cvar("hns_version", VERSION, FCVAR_SERVER)

	gCvarEnabled = register_cvar("hns_enabled", "1")
	if(!get_pcvar_num(gCvarEnabled))
		return;

	new GameNameCvarValue[96];
	format(GameNameCvarValue, 95, "HNS Match Mod v%s", VERSION)

	gCvarPrefix = register_cvar("hns_prefix", "[HNS]")
	gCvarGameName = register_cvar("hns_gamename", GameNameCvarValue)
	gCvarSkyName = register_cvar("hns_skyname", "backalley")
	gCvarLights = register_cvar("hns_lights", "m")
	gCvarVoice = register_cvar("hns_voice", "vox")
	gCvarTimer = register_cvar("hns_timer", "30")
	gCvarSwitch = register_cvar("hns_switch", "5")
	gCvarSlash = register_cvar("hns_slash", "3")
	gCvarNoFlash = register_cvar("hns_noflash", "1")
	gCvarFootsteps = register_cvar("hns_footsteps", "1")
	gCvarRemoveWeapons = register_cvar("hns_removeweapons", "1")
	gCvarRemoveObjects = register_cvar("hns_removeobjects", "1")
	gCvarBlockKill = register_cvar("hns_block_kill", "1")
	gCvarBlockChooseTeam = register_cvar("hns_block_chooseteam", "1")
	gCvarHudColor = register_cvar("hns_hudcolor", "0 100 255")
	gCvarHudPosition = register_cvar("hns_hudposition", "-1.0 0.85")
	gCvarFadeColor = register_cvar("hns_fadecolor", "100 120 150 225")
	gCvarHidersKnife = register_cvar("hns_hiders_knife", "1")
	gCvarHidersArmor = register_cvar("hns_hiders_armor", "100")
	gCvarHidersFlashbangs = register_cvar("hns_hiders_flashbangs", "2")
	gCvarHidersSmokegrenade = register_cvar("hns_hiders_smokegrenade", "1")
	gCvarHidersHegrenade = register_cvar("hns_hiders_hegrenade", "0")
	gCvarSeekersArmor = register_cvar("hns_seekers_armor", "0")
	gCvarSeekersFlashbangs = register_cvar("hns_seekers_flashbangs", "0")
	gCvarSeekersSmokegrenade = register_cvar("hns_seekers_smokegrenade", "0")
	gCvarSeekersHegrenade = register_cvar("hns_seekers_hegrenade", "0")
	gCvarMsgTimer = register_cvar("hns_msg_timer", "")
	gCvarMsgTimesUp = register_cvar("hns_msg_timesup", "")
	gCvarMsgHiders = register_cvar("hns_msg_hiders", "")
	gCvarMsgSeekers = register_cvar("hns_msg_seekers", "")
	gCvarMsgSwitch = register_cvar("hns_msg_switch", "")
	gCvarHookSound = register_cvar("hns_hook_sound", "0")	//光波声音
	gCvarHookSpeed = register_cvar("hns_hook_speed", "800")	//光波速度
	gCvarWinCount = register_cvar("hns_win_count", "7");	//赢a几回合算胜利.
	Match_Team1_Name = register_cvar("hns_team_ct_name", "[CT]");	//CT
	Match_Team2_Name = register_cvar("hns_team_t_name", "[TE]");	//T

	register_cvar("hns_afktime", "0");
	register_cvar("hns_hideknife", "0");

	register_cvar("hnsm_roundtime", "5.0");
	register_cvar("hnsm_train_mode", "1");
	register_cvar("hnsm_watcher_flag", "c");
	register_cvar("hnsm_cur_dm", "0");
	register_cvar("hnsm_srv_id", "0");
	register_cvar("hnsm_signup_size", "5");
	register_cvar("hnsm_signup_timer", "300");
	register_cvar("hnsm_signup_maxdiff", "3.00");
	register_cvar("hnsm_signup_local", "0");
	register_cvar("hnsm_signup_group", "0");
	register_cvar("hnsm_signup_balance", "2");
	register_cvar("hnsm_signup_ignore", "0");
	register_cvar("hnsm_signup_full", "1");
	register_cvar("hnsm_signup_win", "0.50");
	register_cvar("hnsm_signup_lose", "0.50");
	register_cvar("hnsm_signup_cap", "20.00");
	register_cvar("hnsm_signup_base", "0.00");
	register_cvar("hnsm_signup_autosettle", "1");
	register_cvar("hnsm_signup_broadcast", "1");
	register_cvar("hnsm_signup_swaps", "8");
	register_cvar("hnsm_signup_stop1", "1");

	g_tSgPts = TrieCreate();
	register_clcmd("say /signup", "SgCmdSignup");
	register_clcmd("say_team /signup", "SgCmdSignup");
	register_clcmd("say /unsignup", "SgCmdUnsignup");
	register_clcmd("say_team /unsignup", "SgCmdUnsignup");
	register_clcmd("say /signuplist", "SgCmdList");
	register_clcmd("say_team /signuplist", "SgCmdList");
	register_clcmd("say /sgopen", "SgCmdOpen");
	register_clcmd("say_team /sgopen", "SgCmdOpen");
	register_clcmd("say /sgsize", "SgCmdSize");
	register_clcmd("say_team /sgsize", "SgCmdSize");
	register_clcmd("say /sgclose", "SgCmdClose");
	register_clcmd("say_team /sgclose", "SgCmdClose");
	register_clcmd("say /sgrebal", "SgCmdRebal");
	register_clcmd("say_team /sgrebal", "SgCmdRebal");
	register_clcmd("say /sgstart", "SgCmdStart");
	register_clcmd("say_team /sgstart", "SgCmdStart");
	register_clcmd("say /sgreset", "SgCmdReset");
	register_clcmd("say_team /sgreset", "SgCmdReset");
	SgMenuInit();
	SgKindDefaultsAll();
	HubInit();

	g_iSideMap[HT_A] = HSIDE_CT;
	g_iSideMap[HT_B] = HSIDE_T;
	g_fwdState      = CreateMultiForward("hnsm_state_changed", ET_IGNORE, FP_CELL, FP_CELL);
	g_fwdRoundStart = CreateMultiForward("hnsm_round_start",   ET_IGNORE, FP_CELL, FP_CELL);
	g_fwdRoundEnd   = CreateMultiForward("hnsm_round_end",     ET_IGNORE, FP_CELL, FP_CELL, FP_CELL, FP_CELL);
	g_fwdMatchEnd   = CreateMultiForward("hnsm_match_end",     ET_IGNORE, FP_CELL, FP_CELL);

	gMaxPlayers = get_maxplayers();
	gSwitch = get_pcvar_num(gCvarSwitch)
	gSlash = get_pcvar_num(gCvarSlash)
	gMsgSendAudio = get_user_msgid("SendAudio")
	gMsgHudTextArgs = get_user_msgid("HudTextArgs")
	gMsgStatusIcon = get_user_msgid("StatusIcon")
	gMsgScreenFade = get_user_msgid("ScreenFade")
	gFakeEnt = fm_create_entity("info_target")

	register_logevent("eventStartRound",2,"0=World triggered", "1=Round_Start");
	register_logevent("eventEndRound"  ,2,"0=World triggered", "1=Round_Draw", "1=Round_End");
	register_event("HLTV", "eventNewRound", "a", "1=0", "2=0");
	register_event("TextMsg", "eventRestartAttempt", "a", "2=#Game_will_restart_in");
	register_event("ResetHUD", "eventResetHud", "be");
	register_event("DeathMsg", "eventDeathMsg", "a")

	get_pcvar_string(gCvarPrefix, prefix, charsmax(prefix));

	register_message(gMsgHudTextArgs, "msgHudTextArgs");
	register_message(gMsgStatusIcon, "msgStatusIcon");
	register_message(gMsgSendAudio,"msgSendAudio");
	register_message(gMsgTextMsg,"msgTextMsg");
	register_message(gMsgScreenFade, "msgScreenFade");
	register_message(get_user_msgid("ScoreAttrib"), "MessageScoreAttrib");
	register_message(get_user_msgid("ShowMenu"), "msgShowMenu");
	register_message(get_user_msgid("VGUIMenu"), "msgVguiMenu");

	register_forward(FM_PlayerPreThink,"fwdPlayerPreThink");
	register_forward(FM_PlayerPostThink, "fwdPlayerPostThink")
	register_forward(FM_CmdStart, "fwdCmdStart");
	register_forward(FM_Think,"fwdThink");
	register_forward(FM_Touch, "fwdTouch");
	register_forward(FM_AlertMessage, "fwdAlertMessage");
	register_forward(FM_CreateNamedEntity, "fwdCreateNamedEntity");
	register_forward(FM_GetGameDescription,"fwdGetGameDescription");
	register_forward(FM_ClientKill, "fwdClientKill");

	RegisterHam(Ham_TraceAttack, "player", "fw_TraceAttack");
	RegisterHam(Ham_Spawn, "player", "fwdPlayerSpawn",1);
	RegisterHam(Ham_Touch, "worldspawn", "Ham_HookTouch", false);
	RegisterHam(Ham_Touch, "func_wall", "Ham_HookTouch", false);
	RegisterHam(Ham_Touch, "func_breakable", "Ham_HookTouch", false);
	RegisterHam(Ham_Touch, "player", "Ham_HookTouch", false);

	register_clcmd("chooseteam", "clcmd_chooseteam")
	register_clcmd("jointeam", "clcmd_chooseteam")
	register_clcmd("fullupdate", "clcmd_fullupdate")
	register_clcmd("buy", "clcmd_buy");
	register_clcmd("buyequip", "clcmd_buy");
	register_clcmd("+hook","hook_on");
	register_clcmd("-hook","hook_off");
	register_clcmd("say /ct","client_ct");
	register_clcmd("say /tt","client_tt");
	register_clcmd("say /spec","client_spec");

	register_clcmd("say /nc","noclip");
	register_clcmd("say /cp", "Checkpoint")
	register_clcmd("say cp", "Checkpoint")
	register_clcmd("say /gc", "GoCheckpoint")
	register_clcmd("say gc", "GoCheckpoint")
	register_clcmd("say /tp", "GoCheckpoint")
	register_clcmd("say tp", "GoCheckpoint")
	register_clcmd("say /ad", "Match_Menu")
	register_clcmd("say_team /ad", "Match_Menu")
	register_menucmd(register_menuid("HnsmAdMenu"), 1023, "AdMenuKey");
	register_clcmd("say /pause", "CmdPause")
	register_clcmd("say_team /pause", "CmdPause")
	RegisterHookChain(RG_RoundEnd, "RG_RoundEnd_Pre", false);
	RegisterHookChain(RG_CSGameRules_RestartRound, "RG_PauseRestart_Post", true);
	RegisterHookChain(RG_CSGameRules_FlPlayerFallDamage, "RG_FallDamage", true);
	HnsmCamInit();
	register_clcmd("say /sp", "Match_fun_Spawon")
	register_clcmd("say /trainmode", "Cmd_TrainMode")
	register_clcmd("say_team /trainmode", "Cmd_TrainMode")

	register_clcmd("say /rr", "Restart_Game")
	register_clcmd("say_team /rr", "Restart_Game")
	register_clcmd("say /sx", "Restart_Game")
	register_clcmd("say_team /sx", "Restart_Game")


	set_task(1.0, "SetSky");
	set_task(1.0, "SetLights");
	g_msgBarTime = get_user_msgid( "BarTime" );
	g_WinCount = get_cvar_num("hns_win_count");
}


public plugin_cfg()
{
	new file[64];

	get_configsdir(file, 63)
	format(file, 63, "%s/hns.cfg", file)

	if(file_exists(file))
		server_cmd("exec %s", file), server_exec()

	get_pcvar_string(gCvarPrefix, prefix, charsmax(prefix));
	SgKeyInit();
	g_WinCount = get_pcvar_num(gCvarWinCount);
	gSwitch = get_pcvar_num(gCvarSwitch);
	gSlash = get_pcvar_num(gCvarSlash);
	g_Timer = get_pcvar_num(gCvarTimer);
	Match_fun = (get_cvar_num("hnsm_train_mode") != 0);
	if(Match_fun)
	{
		server_cmd("sv_alltalk 1");
		server_cmd("hns_timer 0");
		server_cmd("hns_footsteps 0");
		server_cmd("mp_freezetime 0");
		server_exec();
		gTimer = 0;
		ClearTrainingFreeze();
	}

	set_task(1.0, "tskCheckPlayersAFK",_,_,_,"b");

	SgSqlInit();
	if (g_hSgSql == Empty_Handle)
	{
		g_iSgSqlRetries = 0;
		set_task(1.0, "SgSqlInitDelayed");
	}
	HnsmLangInit();
	HnsmVoiceInit();
	HnsmKindCacheRevSpawns();
	set_task(30.0, "SgKindSyncTick", _, _, _, "b");
}

public plugin_precache()
{
	register_cvar("hnsm_hud4_busy", "0");

	gHostage = fm_create_entity("hostage_entity");
	engfunc(EngFunc_SetOrigin, gHostage, gHostageOrigin);
	engfunc(EngFunc_SetSize, gHostage, gHostageMin, gHostageMax);
	dllfunc(DLLFunc_Spawn, gHostage);
	precache_sound("weapons/xbow_hit2.wav");
	precache_model("models/player/gign/gign.mdl");
	precache_model("models/player/terror/terror.mdl");
	HnsmPrecacheSounds();

	gBuyzone =  fm_create_entity("func_buyzone");
	engfunc(EngFunc_SetSize, gBuyzone, gBuyzoneMin, gBuyzoneMax)
	dllfunc(DLLFunc_Spawn, gBuyzone)
	Sbeam = precache_model("sprites/laserbeam.spr");
}

public plugin_end()
{
	HnsmCamApply(false);
	if (g_hSgSql != Empty_Handle)
		SQL_FreeHandle(g_hSgSql);
    gCountCTScore = 0;
    gCountTScore = 0;
	if (g_fwdState)
		DestroyForward(g_fwdState);
	if (g_fwdRoundStart)
		DestroyForward(g_fwdRoundStart);
	if (g_fwdRoundEnd)
		DestroyForward(g_fwdRoundEnd);
	if (g_fwdMatchEnd)
		DestroyForward(g_fwdMatchEnd);
}

public client_ct(id)
{
	if(!is_user_connected(id))
	{
		return PLUGIN_HANDLED;
	}

	if(Match_stats_bp && !Match_stats)
	{
		if(!(cs_get_user_team(id) == CS_TEAM_CT))
		{
			HnsmForceTeam(id, CS_TEAM_CT);
			hnsm_say_prefix(id, prefix, "MATCH_TO_CT");
		}
		else
		{
			hnsm_say_prefix(id, prefix, "MATCH_ALREADY_CT");
		}
	}
	else
	{
		hnsm_say_prefix(id, prefix, "MATCH_BP_OFF");
	}
	return PLUGIN_HANDLED;
}

public client_tt(id)
{
	if(!is_user_connected(id))
	{
		return PLUGIN_HANDLED;
	}

	if(Match_stats_bp && !Match_stats)
	{
		if(!(cs_get_user_team(id) == CS_TEAM_T))
		{
			HnsmForceTeam(id, CS_TEAM_T);
			hnsm_say_prefix(id, prefix, "MATCH_TO_T");
		}
		else
		{
			hnsm_say_prefix(id, prefix, "MATCH_ALREADY_T");
		}

	}
	else
	{
		hnsm_say_prefix(id, prefix, "MATCH_BP_OFF");
	}
	return PLUGIN_HANDLED;
}

public client_spec(id)
{
	if(!is_user_connected(id))
	{
		return PLUGIN_HANDLED;
	}

	if(!Match_stats)
	{
		if (!(cs_get_user_team(id) == CS_TEAM_SPECTATOR))
		{
			HnsmSetSpectator(id);
			hnsm_say_prefix(id, prefix, "MATCH_TO_SPEC");
		}
		else
		{
			hnsm_say_prefix(id, prefix, "MATCH_ALREADY_SPEC");
		}
	}
	else
	{
		hnsm_say_prefix(id, prefix, "MATCH_BP_OFF");
	}
	return PLUGIN_HANDLED;
}

public MessageScoreAttrib(iMsgID, iDest, iReceiver)
{
	new iPlayer = get_msg_arg_int(1);
	if(is_user_alive(iPlayer) && (hnsm_is_admin(iPlayer) || (get_user_flags(iPlayer) & ADMIN_KICK)))
	{
		set_msg_arg_int(2, ARG_BYTE, SCOREATTRIB_VIP);
	}
}

public tskCheckPlayersAFK()
{
	if (get_cvar_num("hns_afktime") <= 0)
		return PLUGIN_HANDLED;
	for(new id = 1; id <= gMaxPlayers; id++)
	{
		if(is_user_connected(id))
		{
			if (Match_fun)
			{
				afk_stats[id] = false;
				g_afktime[id] = 0.0;
			}
			else
			{
				if (is_user_alive(id) && !is_user_bot(id) && !is_user_hltv(id) && g_spawned[id] && gTimer <= 0)
				{
					new newangle[3];
					get_user_origin(id, newangle);

					if(newangle[0] == g_oldangles[id][0] && newangle[1] == g_oldangles[id][1] && newangle[2] == g_oldangles[id][2] )
					{
						g_afktime[id] += 1.0;
						check_afktime(id);
					}
					else
					{
						g_oldangles[id][0] = newangle[0];
						g_oldangles[id][1] = newangle[1];
						g_oldangles[id][2] = newangle[2];
						afk_stats[id] = false;
						g_afktime[id] = 0.0;
					}
				}
				new name[32];
				get_user_name(id, name, charsmax(name));

				// client_print(id, print_chat,"检测afk: %f 倒计时: %d 状态: %s", g_afktime[id], gTimer, afk_stats[id] ? "true" : "false")
				if(afk_stats[id] && is_user_alive(id))
				{
					if (HnsmKindAfkKick(id))
					{
						afk_stats[id] = false;
						g_afktime[id] = 0.0;
						continue;
					}
					new CurHp = get_user_health(id);
					set_user_health(id, CurHp-10);
					set_dhudmessage(255, 0, 0, -1.0, 0.50, 0, 0.0, 1.0, 0.0, 0.0);
					new szAfk[128];
					HnsmText(id, "MATCH_AFK_PUNISH", szAfk, charsmax(szAfk));
					show_dhudmessage(id, "%s", szAfk);
					if(get_user_health(id) < 30)
					{
						hnsm_print_all("MATCH_AFK_BROADCAST", name, get_user_health(id));
					}
				}
				else if(!is_user_alive(id))
				{
					afk_stats[id] = false;
					g_afktime[id] = 0.0;
				}
			}
		}
	}
	return PLUGIN_HANDLED;
}

check_afktime(id)
{
	new maxafktime = get_cvar_num("hns_afktime");
	if (maxafktime <= 0)
		return;
	if (maxafktime < MIN_AFK_TIME)
	{
		maxafktime = MIN_AFK_TIME;
		set_cvar_num("hns_afktime", MIN_AFK_TIME);
	}

	if (g_afktime[id] > maxafktime)
	{
		afk_stats[id] = true;
	}

	if( g_afktime[id] >= 60 && !afk_stats[id] )
	{
		//ColorChat(id, BLUE,"你在当前位置已挂机将近^3 2 ^1分钟,马上就会受到系统制裁,请移动你的位置!");
		set_dhudmessage(255, 0, 0, -1.0, 0.45, 0, 0.0, 1.0, 0.0, 0.0);
		new szAfkWarn[128];
		HnsmText(id, "MATCH_AFK_WARN", szAfkWarn, charsmax(szAfkWarn));
		show_dhudmessage(id, "%s", szAfkWarn);
	}
}


public fw_TraceAttack(victim, attacker, Float:damage, Float:direction[3], tr, damage_type)
{
	if(!Match_stats_bp)
	{
	  new clip, bpammo
	  new weapon = get_user_weapon(attacker, clip, bpammo)
		if(cs_get_user_team(attacker) == CS_TEAM_T && cs_get_user_team(victim) == CS_TEAM_CT && weapon == CSW_KNIFE)
		{
			hnsm_say(attacker, "MATCH_BP_NO_ATTACK");
			return HAM_SUPERCEDE;
		}
	}
	return HAM_IGNORED;
}

public Checkpoint(id)
{
	if(Match_fun)
	{
		if (gCheckpoint[id])
		{
			gLastCheckpointPos[id][0]=gCheckpointPos[id][0]
			gLastCheckpointPos[id][1]=gCheckpointPos[id][1]
			gLastCheckpointPos[id][2]=gCheckpointPos[id][2]

		}

		pev(id, pev_origin, gCheckpointPos[id])
		gCheckpointPos[id][2] += 5
		gCheckpoint[id]=true
		gChecks[id]++

		return PLUGIN_HANDLED
	}
	return PLUGIN_HANDLED
}

public GoCheckpoint(id)
{
	if(Match_fun)
	{
		if (!gCheckpoint[id])
		{
			ColorChat(id, BLUE,"%s You don't have a checkpoint", prefix)

			return PLUGIN_CONTINUE
		}
		move_to_check(id)
		gGoChecks[id]++

		set_pev(id, pev_flags, pev(id, pev_flags) | FL_DUCKING)
		engfunc(EngFunc_SetSize, id, {-16, -16, -18}, {16, 16, 18})

		return PLUGIN_HANDLED
	}
	return PLUGIN_HANDLED
}

stock move_to_check(id)
{
	new vVelocity[3]
	set_pev( id, pev_velocity, vVelocity )

	engfunc(EngFunc_SetOrigin, id, gCheckpointPos[id])

	return PLUGIN_CONTINUE
}

public Ham_HookTouch(ent, id)
{
	if(is_user_alive(id))
	{
		get_user_origin(id, g_iHookWallOrigin[id]);
		if(is_user_alive(ent))
			get_user_origin(ent, hookorigin[id]);
	}
}

public fwdPlayerSpawn(id)
{
	if(is_user_connected(id))
	{
		if (Match_stats)
			HnsmCamOnSpawn(id);
		if(gFirstspawn[id])
		{
			if(Match_stats)
			{
				if (is_user_alive(id))
				{
					if (!(g_bSgMatch && SgIsActiveRosterPlayer(id)))
					{
						hnsm_say(id, "MATCH_MOVED_SPECTATOR");
						HnsmSetSpectator(id);
					}
				}
			}
		}
		gFirstspawn[id] = false;

		if(Match_fun && is_user_alive(id))
		{
			set_user_godmode(id, 1)
		}
	}
}

public noclip(id)
{
	if (callfunc_begin("hnsm_train_toggle_noclip", "hnsm_training.amxx") == 1)
	{
		callfunc_push_int(id);
		callfunc_end();
	}
	else
		hnsm_say_prefix(id, prefix, "MATCH_TRAIN_MISSING");
	return PLUGIN_HANDLED;
}

public RG_FallDamage(id)
{
	if (Match_stats || !is_user_connected(id))
		return HC_CONTINUE;
	new dmg = floatround(Float:GetHookChainReturn(ATYPE_FLOAT));
	if (dmg > 0)
		ColorChat(id, GREEN, "^4[Mix]^1 %L", id, "MATCH_FALL_DMG", dmg);
	return HC_CONTINUE;
}


public StartMatch(id)
{
	if(Match_stats)
	{
		hnsm_say_prefix(id, prefix, "MATCH_ALREADY_STARTED");
		return PLUGIN_HANDLED;
	}
	else
	{
		iCountdown = 5;
	}

	SgKindApply(g_iSgKind);
	Match_stats = true;
	Match_fun = false;
	set_cvar_num("hns_timer", g_Timer);
	Match_stats_bp = false;
	g_bMixClosed = false;
	g_bPaused = false;
	g_iPauseTimer = 0;
	g_bPhaseLive = false;
	g_iMatchRound = 0;
	g_iRoundElapsed = 0;
	AutoAssignIdle();
	AssignRosters();
	HnsmKindStartMatch();
	HnsmCamApply(true);
	FireState(HS_IDLE, HS_WAIT);

	HnsmShowMatchTypeHud();
	set_task(1.0, "hud_start", 228, _, _, "a", 5);
	set_task(6.0, "HnsmMatchOpenSound", 228, _, _, "a", 1);
	set_task(6.9, "func_live", 228, _, _, "a", 1);
	set_task(9.0, "hud_live", 228,_,_,"a",1);
	for( new i = 1; i <= gMaxPlayers; i++ )
	{
		if(is_user_connected(i))
			set_task(0.5, "MsgBar",i);
	}

	if(id && get_user_godmode(id))
	{
		set_user_godmode(id, 0);
	}

	if (id)
	{
		new name[32];
		get_user_name(id, name, charsmax(name));
		hnsm_say_prefix(0, prefix, "MATCH_START_ANNOUNCE", name);
	}
	else
		hnsm_say_prefix(0, prefix, "MATCH_START_ANNOUNCE_SYSTEM");
	return PLUGIN_HANDLED;
}

public MsgBar(id)
{
	if(!is_user_connected(id) || g_msgBarTime == 0)
		return;

	message_begin( MSG_ONE , g_msgBarTime , {0,0,0} , id);
	write_short(6);
	message_end();
}

public pov_record()
{
	new jogador[32], numjogadores, i;

	get_players(jogador, numjogadores, "h");

	new time_date[32];
	new map_name[32];

	get_mapname ( map_name, 31 );

	get_time("%d-%m-%Y_%H-%M",time_date,31);

	for(i = 0; i < numjogadores; i++)
	{
		if(is_user_connected(jogador[i]))
		{
			if(cs_get_user_team(jogador[i]) != CS_TEAM_SPECTATOR)
			{
				new demo[256];

				formatex(demo, sizeof(demo), "HNS_Match_%s_%s", time_date, map_name);

				client_cmd(jogador[i], "stop");

				while(replace(demo,255,"/","_")) {}
				while(replace(demo,255,"\","_")) {}
				while(replace(demo,255,":","_")) {}
				while(replace(demo,255,"*","_")) {}
				while(replace(demo,255,"?","_")) {}
				while(replace(demo,255,">","_")) {}
				while(replace(demo,255,"<","_")) {}
				while(replace(demo,255,"|","_")) {}

				client_cmd(jogador[i], "record ^"%s.dem.dem^"", demo);
			}
		}
	}
}

SetHudBusy(Float:seconds)
{
	g_flHudBusyUntil = get_gametime() + seconds;
	set_cvar_num("hnsm_hud4_busy", 1);
}

public hud_finish_ct()
{
	get_pcvar_string(Match_Team1_Name, team1_name, charsmax(team1_name));
	SetHudBusy(10.5);
	set_hudmessage(0, 128, 0, -1.0, 0.40, 2, 0.1, 10.0, 0.01, 0.01, HUDCHANNEL)
	HnsmShowHudAll("MATCH_FINISH_WINNER", team1_name);
}

public hud_finish_t()
{
	get_pcvar_string(Match_Team2_Name, team2_name, charsmax(team2_name));
	SetHudBusy(10.5);
	set_hudmessage(0, 128, 0, -1.0, 0.40, 2, 0.1, 10.0, 0.01, 0.01, HUDCHANNEL)
	HnsmShowHudAll("MATCH_FINISH_WINNER", team2_name);
}



public Match_stats_hud()
{
}

public Restart_Game(id)
{
	if( hnsm_is_admin(id) || (get_user_flags( id ) & ADMIN_BAN) )
	{
		new name[32];
		get_user_name(id, name, charsmax(name));
		hnsm_print_all("MATCH_ROUND_RESTARTED", name);
		SafeRestart();
	}
	else
	{
		hnsm_say(id, "NO_ACCESS");
	}
}

public Cmd_TrainMode(id)
{
	if (!hnsm_is_admin(id))
	{
		hnsm_say_prefix(id, prefix, "NO_ACCESS");
		return PLUGIN_HANDLED;
	}
	if (Match_stats)
	{
		hnsm_say_prefix(id, prefix, "MATCH_MODE_BUSY");
		return PLUGIN_HANDLED;
	}
	if (!SetTrainMode(!Match_fun, id))
	{
		if (Match_fun)
			hnsm_say_prefix(id, prefix, "MATCH_MODE_NOW_TRAIN");
		else
			hnsm_say_prefix(id, prefix, "MATCH_MODE_NOW_PUBLIC");
	}
	return PLUGIN_HANDLED;
}

ClearTrainingFreeze(bool:fade = false)
{
	for (new i = 1; i <= gMaxPlayers; i++)
	{
		if (!is_user_connected(i) || !is_user_alive(i))
			continue;
		if (pev(i, pev_flags) & FL_FROZEN)
		{
			set_pev(i, pev_flags, pev(i, pev_flags) & ~FL_FROZEN);
			set_pev(i, pev_velocity, Float:{0.0,0.0,0.0});
			if (fade)
				FadeScreen(i, 0);
		}
	}
}

ApplyIdleModeCvars()
{
	if (Match_fun)
	{
		set_cvar_num("hns_timer", 0);
		set_cvar_num("mp_freezetime", 0);
		set_cvar_num("hns_footsteps", 0);
		gTimer = 0;
		server_cmd("sv_alltalk 1");
	}
	else
	{
		set_cvar_num("hns_timer", g_Timer);
		set_cvar_num("hns_footsteps", 1);
		server_cmd("sv_alltalk 0");
	}
}

SetTrainMode(bool:on, id = 0)
{
	if (Match_stats)
	{
		if (id > 0 && is_user_connected(id))
			hnsm_say_prefix(id, prefix, "MATCH_MODE_BUSY");
		return 0;
	}
	if (Match_fun == on)
		return 0;
	Match_fun = on;
	set_cvar_num("hnsm_train_mode", on ? 1 : 0);
	ApplyIdleModeCvars();
	server_cmd("mp_freezetime 0");
	if (on)
	{
		gTimer = 0;
		set_cvar_num("hns_timer", 0);
		set_cvar_num("mp_freezetime", 0);
		ClearTrainingFreeze(true);
		for (new i = 1; i <= gMaxPlayers; i++)
		{
			if (is_user_connected(i) && is_user_alive(i))
				set_user_godmode(i, 1);
		}
		hnsm_say_prefix(0, prefix, "MATCH_MODE_NOW_TRAIN");
	}
	else
	{
		gTimer = g_Timer;
		for (new i = 1; i <= gMaxPlayers; i++)
		{
			if (!is_user_connected(i))
				continue;
			set_user_godmode(i, 0);
		}
		if (callfunc_begin("hnsm_train_clear_all", "hnsm_training.amxx") == 1)
			callfunc_end();
		hnsm_say_prefix(0, prefix, "MATCH_MODE_NOW_PUBLIC");
	}
	SafeRestart(true);
	return 1;
}


public SetSky()
{
	set_cvar_num("sv_skycolor_r", 0)
	set_cvar_num("sv_skycolor_g", 0)
	set_cvar_num("sv_skycolor_b", 0)

	new SkyName[32]
	get_pcvar_string(gCvarSkyName, SkyName, 31)

	if(strlen(SkyName) > 0)
		server_cmd("sv_skyname %s", SkyName)
}

public SetLights()
{
	new Lights[32]
	get_pcvar_string(gCvarLights, Lights, 31)

	if(strlen(Lights) > 0)
		engfunc(EngFunc_LightStyle, 0, Lights)

	set_task(10.0, "SetLights")
}


public eventNewRound()
{
	if(get_pcvar_num(gCvarRemoveObjects) && gRound == 0)
		RemoveEntities();

	gRound++

	if (Match_stats && !g_bPaused)
	{
		new t1[32], t2[32];
		get_pcvar_string(Match_Team1_Name, t1, charsmax(t1));
		get_pcvar_string(Match_Team2_Name, t2, charsmax(t2));
		hnsm_say_prefix(0, prefix, "MATCH_SCORE_HUD", t1, gCountCTScore, gCountTScore, t2);
	}
	return PLUGIN_CONTINUE;
}

public eventRestartAttempt()
{
	new players[32], num;
	get_players(players, num, "a");

	for (new i; i < num; ++i)
		gRestartAttempt[players[i]] = true;
}

public eventResetHud(id)
{
	if(gRestartAttempt[id])
	{
		gRestartAttempt[id] = false;
		return;
	}

	eventPlayerSpawn(id);

	g_spawned[id] = false;

	new sid[1];
	sid[0] = id;
	set_task(0.75, "delayedSpawn",_, sid, 1);
	return;
}


public delayedSpawn(sid[])
{
	get_user_origin(sid[0], g_oldangles[sid[0]]);
	g_spawned[sid[0]] = true;
	return PLUGIN_HANDLED;
}

public eventPlayerSpawn(id)
	set_task(0.1, "GiveItems", id);

public eventDeathMsg()
{
	new id = read_data(2);
	if (id < 1 || id > gMaxPlayers || !is_user_connected(id))
		return;

	if(gTimer > 0 && get_user_team(id) == 2)
		set_pev(id, pev_flags, pev(id, pev_flags) & ~FL_FROZEN);
	client_cmd(id, "spec_mode 4");
}

public GiveItems(id)
{
	if(!is_user_connected(id) || is_user_connecting(id))
		return;

	if(Match_stats)
	{
		if(cs_get_user_team(id) == CS_TEAM_CT)
		{
			set_user_health(id, Match_HP_CT)
			set_user_armor(id, Match_armor_CT)
		}
		else if(cs_get_user_team(id) == CS_TEAM_T)
		{
			set_user_health(id, Match_HP_T)
			set_user_armor(id, Match_armor_T)
		}
	}
	/*else
	{
		set_user_health(id, 100)
		set_user_armor(id, 100)
	}*/

	cs_reset_user_model(id)
	HnsmKindApplyReverse(id)
	fm_strip_user_weapons(id)

	if (g_bPaused)
	{
		fm_give_item(id, "weapon_knife")
		set_user_godmode(id, 1)
		set_pev(id, pev_flags, pev(id, pev_flags) & ~FL_FROZEN)
		return;
	}

	switch(get_user_team(id))
	{
		case 1:
		{
			if(get_pcvar_num(gCvarHidersKnife))
				fm_give_item(id, "weapon_knife")

			if(get_pcvar_num(gCvarHidersFlashbangs))
			{
				fm_give_item(id, "weapon_flashbang")
				cs_set_user_bpammo(id, CSW_FLASHBANG, get_pcvar_num(gCvarHidersFlashbangs))
			}

			if(get_pcvar_num(gCvarHidersSmokegrenade))
				fm_give_item(id, "weapon_smokegrenade")

			if(get_pcvar_num(gCvarHidersHegrenade))
				fm_give_item(id, "weapon_hegrenade")

			if(get_pcvar_num(gCvarHidersArmor))
				cs_set_user_armor(id, get_pcvar_num(gCvarHidersArmor), CS_ARMOR_KEVLAR)
		}

		case 2:
		{
			fm_give_item(id, "weapon_knife")

			if(get_pcvar_num(gCvarSeekersFlashbangs))
			{
				fm_give_item(id, "weapon_flashbang")
				cs_set_user_bpammo(id, CSW_FLASHBANG, get_pcvar_num(gCvarSeekersFlashbangs))
			}

			if(get_pcvar_num(gCvarSeekersSmokegrenade))
				fm_give_item(id, "weapon_smokegrenade")

			if(get_pcvar_num(gCvarSeekersHegrenade))
				fm_give_item(id, "weapon_hegrenade")

			if(get_pcvar_num(gCvarSeekersArmor))
				cs_set_user_armor(id, get_pcvar_num(gCvarSeekersArmor), CS_ARMOR_KEVLAR)
		}
	}
}

public msgSendAudio(msg_id, msg_dest, msg_entity)
{
	static message[10];
	get_msg_arg_string( 2, message, sizeof message - 1 );

	switch(message[7])
	{
		case 'c', 't', 'r': return PLUGIN_HANDLED;
	}

	return PLUGIN_CONTINUE;
}

public msgTextMsg(msg_id, msg_dest, msg_entity)
{
	static message[3];
	get_msg_arg_string( 2, message, sizeof message - 1 );

	switch(message[1])
	{
		case 'C', 'T', 'R': return PLUGIN_HANDLED;
	}

	static buffer[32];
	get_msg_arg_string(2, buffer, sizeof buffer - 1);

	if(equali(buffer, gHostagesRescued))
		return 1;

	return PLUGIN_CONTINUE;
}

public msgHudTextArgs()
{
	static arg[24];
	get_msg_arg_string(1, arg, 23);

	if (equal(arg, gHaveBomb))
		return PLUGIN_HANDLED;

	return PLUGIN_CONTINUE;
}

public msgStatusIcon()
{
	if (get_msg_arg_int(1) == 0)
		return PLUGIN_CONTINUE;

	static arg[4];
	new icon[8];
	get_msg_arg_string(2, icon, 7)
	get_msg_arg_string(2, arg, 3);

	if (equal(arg, gIconC4) || equal(icon, "buyzone"))
		return PLUGIN_HANDLED;

	return PLUGIN_CONTINUE;
}


public msgScreenFade(msgid, dest, id)
{
	if(is_user_alive(id) && get_pcvar_num(gCvarNoFlash) == get_user_team(id))
	{
		static data[4];
		data[0] = get_msg_arg_int(4);
		data[1] = get_msg_arg_int(5)
		data[2] = get_msg_arg_int(6);
		data[3] = get_msg_arg_int(7)

		if(data[0] == 255 && data[1] == 255 && data[2] == 255 && data[3] > 199)
			return PLUGIN_HANDLED;
	}

	return PLUGIN_CONTINUE
}

public fwdPlayerPreThink(id)
{
	if (is_user_connected(id))
		HnsmGuardPlayerState(id);
	if (Match_stats && is_user_connected(id))
		HnsmCamEnforce(id);

	if(!is_user_alive(id))
		return FMRES_IGNORED;

	if(get_pcvar_num(gCvarFootsteps) == get_user_team(id))
		set_pev(id, pev_flTimeStepSound, 999);

	return FMRES_IGNORED;
}

public fwdPlayerPostThink(id)
{
	if(is_user_alive(id))
		CS_SET_USER_MAPZONES(id, CS_GET_USER_MAPZONES(id) & ~BIT_BUYZONE)
}


public fwdCmdStart(id, handle)
{
	if(!is_user_alive(id))
		return FMRES_IGNORED;

	static temp, weapon;
	weapon = get_user_weapon(id, temp, temp);

	if(weapon == CSW_KNIFE && get_user_team(id) == 1)
	{
		if(Match_stats_bp)
		{
			static button
			button = get_uc(handle, UC_Buttons);

			if(button & IN_ATTACK && !gAllowSlash)
				button = (button & ~IN_ATTACK) | IN_ATTACK2;

			set_uc(handle, UC_Buttons, button);

			return FMRES_SUPERCEDE;
		}
	}

	else if(weapon == CSW_KNIFE && get_user_team(id) == 2)
	{
		static button
		button = get_uc(handle, UC_Buttons);

		if(button & IN_ATTACK && !gAllowSlash)
			button = (button & ~IN_ATTACK) | IN_ATTACK2;

		set_uc(handle, UC_Buttons, button);

		return FMRES_SUPERCEDE;
	}

	return FMRES_IGNORED;
}

public fwdTouch(ptr, ptd)
{
	if(!get_pcvar_num(gCvarRemoveWeapons) || !pev_valid(ptr) || !is_user_connected(ptd))
		return FMRES_IGNORED;

	new classname[32];
	pev(ptr, pev_classname, classname, 31);

	if(equali(classname,"weaponbox"))
		engfunc(EngFunc_RemoveEntity, ptr);

	else if(containi(classname,"weapon_") != -1)
		engfunc(EngFunc_RemoveEntity, ptr);

	return FMRES_IGNORED;
}


public fwdCreateNamedEntity(iClassname)
{
	static szClassname[sizeof gWeaponC4 + 1];

	engfunc(EngFunc_SzFromIndex, iClassname, szClassname, sizeof gWeaponC4);

	if (equal(szClassname, gWeaponC4))
		return FMRES_SUPERCEDE;

	return FMRES_IGNORED;
}

public fwdAlertMessage(at_type, message[])
{
	if(at_type != _:at_logged)
		return FMRES_IGNORED;

	if(contain(message, gSpawnedWithBomb) != -1)
	{
		static players[32], num;
		get_players(players, num, "ae", gTeamNames[TA_T]);

		for (new i; i < num; ++i)
			set_pev(players[i], pev_body, 0);

		return FMRES_SUPERCEDE;
	}

	return FMRES_IGNORED;
}

public fwdGetGameDescription()
{
	new GameName[32]
	get_pcvar_string(gCvarGameName, GameName, 31);
	forward_return(FMV_STRING, GameName)

	return FMRES_SUPERCEDE;
}

public fwdClientKill(id)
{
	if(get_pcvar_num(gCvarBlockKill))
		return FMRES_SUPERCEDE;

	return FMRES_IGNORED;
}

public fwdThink(ent)
{
	if(!pev_valid(ent))
		return FMRES_IGNORED;

	if(ent == gFakeEnt)
		FakeFrame(ent);

	return FMRES_IGNORED;
}

public client_connect(id)
	gIsConnected[id] = true;

/*public client_disconnect(id)
{
	remove_hook(id);
	gFirstspawn[id] = true;
	gIsConnected[id] = false;
}*/
public client_disconnected(id)
{
	remove_hook(id);
	gFirstspawn[id] = true;
	gIsConnected[id] = false;
	SgOnDisconnect(id);
	g_iRoster[id] = HT_NONE;
	SgMenuDisconnect(id);
	AdMenuDisconnect(id);
	g_bKindAfkKicked[id] = false;
	HnsmKindOnDisconnect(id);
	g_iHnsmLang[id] = 0;
	g_bHnsmLangQueried[id] = false;
	g_szSgPlayerId[id][0] = EOS;
	HnsmVoiceOnDisconnect(id);
}

public client_putinserver(id)
{
	gFirstspawn[id] = true;
	g_afktime[id] = 0.0;
	afk_stats[id] = false;
	g_bKindAfkKicked[id] = false;
	g_szSgPlayerId[id][0] = EOS;

	set_task(0.2, "TaskAutoTeam", id);
	set_task(3.0, "Match_fun_Spawon",id);
	set_task(2.0, "SgTaskLoad", id);
	HnsmLangOnConnect(id);
	HnsmVoiceOnConnect(id);
}

public client_authorized(id)
{
	if (!is_user_bot(id) && !is_user_hltv(id))
	{
		HnsmLangLoad(id);
		HnsmVoiceLoad(id);
		SgResolveConnect(id);
	}
}

public TaskAutoTeam(id)
{
	if (!is_user_connected(id) || is_user_hltv(id) || is_user_bot(id))
		return;
	if (is_user_connecting(id))
	{
		set_task(0.2, "TaskAutoTeam", id);
		return;
	}
	if (Match_stats || g_bSgMatch || g_bSgLaunchPending)
	{
		if (g_bSgMatch && SgIsActiveRosterPlayer(id))
		{
			SgResolveConnect(id);
			if (cs_get_user_team(id) == CS_TEAM_T || cs_get_user_team(id) == CS_TEAM_CT)
				return;
		}
		if (cs_get_user_team(id) != CS_TEAM_SPECTATOR || is_user_alive(id))
			HnsmSetSpectator(id);
		return;
	}
	if (g_eSgState == SG_LOCKED)
	{
		SgResolveConnect(id);
		if (cs_get_user_team(id) == CS_TEAM_T || cs_get_user_team(id) == CS_TEAM_CT)
			return;
		if (cs_get_user_team(id) != CS_TEAM_SPECTATOR || is_user_alive(id))
			HnsmSetSpectator(id);
		return;
	}
	PutOnSmallerSide(id);
}

AutoAssignIdle()
{
	if (g_bSgMatch || g_bSgLaunchPending)
		return;
	for (new id = 1; id <= gMaxPlayers; id++)
	{
		if (!is_user_connected(id) || is_user_connecting(id) || is_user_hltv(id) || is_user_bot(id))
			continue;
		PutOnSmallerSide(id);
	}
}

PutOnSmallerSide(id)
{
	if (is_user_connecting(id) || g_bSgLaunchPending)
		return;
	new CsTeams:team = cs_get_user_team(id);
	if (team == CS_TEAM_T || team == CS_TEAM_CT)
		return;

	new iT, iCT;
	for (new i = 1; i <= gMaxPlayers; i++)
	{
		if (!is_user_connected(i) || is_user_hltv(i))
			continue;
		new CsTeams:side = cs_get_user_team(i);
		if (side == CS_TEAM_T)
			iT++;
		else if (side == CS_TEAM_CT)
			iCT++;
	}

	new CsTeams:pick;
	if (iT < iCT)
		pick = CS_TEAM_T;
	else if (iCT < iT)
		pick = CS_TEAM_CT;
	else
		pick = random_num(0, 1) ? CS_TEAM_T : CS_TEAM_CT;

	HnsmForceTeam(id, pick, true);
	if (pick == CS_TEAM_CT)
		hnsm_say_prefix(id, prefix, "MATCH_AUTO_CT");
	else
		hnsm_say_prefix(id, prefix, "MATCH_AUTO_T");
}

public Match_fun_Spawon(id)
{
	if (!is_user_connected(id) || is_user_connecting(id))
		return;
	new iTeam = get_user_team(id);
	if (Match_fun && !is_user_alive(id) && (iTeam == 1 || iTeam == 2))
	{
		hnsm_say_prefix(id, prefix, "MATCH_WARMUP_RESPAWN");
		spawn(id);
	}
}

public Match_fun_Spawons(id)
{
	if (!is_user_connected(id) || is_user_connecting(id))
		return;
	new iTeam = get_user_team(id);
	if (iTeam == 1 || iTeam == 2)
		spawn(id);
}

public msgShowMenu(msgid, dest, id)
{
	static team_select[] = "#Team_Select";
	static menu_text[sizeof team_select];
	get_msg_arg_string(4, menu_text, charsmax(menu_text));
	if (!equal(menu_text, team_select))
		return PLUGIN_CONTINUE;
	if (!get_pcvar_num(gCvarBlockChooseTeam))
		return PLUGIN_CONTINUE;
	if (id >= 1 && id <= gMaxPlayers)
		set_task(0.1, "TaskAutoTeam", id);
	return PLUGIN_HANDLED;
}

public msgVguiMenu(msgid, dest, id)
{
	if (get_msg_arg_int(1) != 2)
		return PLUGIN_CONTINUE;
	if (!get_pcvar_num(gCvarBlockChooseTeam))
		return PLUGIN_CONTINUE;
	if (id >= 1 && id <= gMaxPlayers)
		set_task(0.1, "TaskAutoTeam", id);
	return PLUGIN_HANDLED;
}

public clcmd_chooseteam(id)
{
	if(get_pcvar_num(gCvarBlockChooseTeam))
	{
		if (id >= 1 && id <= gMaxPlayers)
			set_task(0.1, "TaskAutoTeam", id);
		return PLUGIN_HANDLED;
	}

	return PLUGIN_CONTINUE;
}

public clcmd_buy(id)
	return PLUGIN_HANDLED;

public clcmd_fullupdate(id)
	return PLUGIN_HANDLED_MAIN;

GetWinningTeam()
{
	new WinId;

	for(new i = 1; i <= gMaxPlayers; i++)
	{
		if(is_user_alive(i) && get_user_team(i) == 1)
		{
			WinId = 1;

			if(get_pcvar_num(gCvarSwitch) && gSwitch <= 0)
				WinId = 3

			return WinId;
		}

		else if(is_user_alive(i) && get_user_team(i) == 2)
			WinId = 2;
	}

	return WinId;
}

PlayersInBothTeams()
{
	new Count;

	for(new i = 1; i <= gMaxPlayers; i++)
	{
		if(get_user_team(i) == 1)
			Count = 1

		if(get_user_team(i) == 2)
			Count = 2

		if(Count == 2)
			return 1;
	}

	return 0;
}

GetHudPosition(&Float:x, &Float:y)
{
	new Position[19], PositionX[6], PositionY[6]

	get_pcvar_string(gCvarHudPosition, Position, 18)
	parse(Position, PositionX, 6, PositionY, 6)

	x = str_to_float(PositionX)
	y = str_to_float(PositionY)
}

GetHudColor(&r, &g, &b)
{
	new Colors[16], Red[4], Green[4], Blue[4]
	get_pcvar_string(gCvarHudColor, Colors, 15)

	parse(Colors, Red, 3, Green, 3, Blue, 3)
	r = str_to_num(Red)
	g = str_to_num(Green)
	b = str_to_num(Blue)
}

GetFadeColor(&r, &g, &b, &a)
{
	new Colors[16], Red[4], Green[4], Blue[4], Alpha[4];
	get_pcvar_string(gCvarFadeColor, Colors, 15)

	parse(Colors, Red, 3, Green, 3, Blue, 3, Alpha, 3)
	r = str_to_num(Red)
	g = str_to_num(Green)
	b = str_to_num(Blue)
	a = str_to_num(Alpha)
}

SwapTeams()
{
	for(new i = 1; i <= gMaxPlayers; i++)
	{
		if (!is_user_connected(i) || is_user_connecting(i))
			continue;
		switch(get_user_team(i))
		{
			case 1: cs_set_user_team(i, 2)
			case 2: cs_set_user_team(i, 1)
		}
	}
	new tmp = g_iSideMap[HT_A];
	g_iSideMap[HT_A] = g_iSideMap[HT_B];
	g_iSideMap[HT_B] = tmp;
}

FakeFrame(entid)
{
	if (g_bPaused)
	{
		set_pev(entid, pev_nextthink, get_gametime() + 1.0);
		return PLUGIN_HANDLED;
	}

	if (Match_fun)
	{
		gTimer = 0;
		if (get_pcvar_num(gCvarTimer) != 0)
			set_cvar_num("hns_timer", 0);
		if (get_cvar_num("mp_freezetime") != 0)
			set_cvar_num("mp_freezetime", 0);
		ClearTrainingFreeze();
	}

	new Float:flNow = get_gametime();
	new bool:bHudBusy = (flNow < g_flHudBusyUntil) || (!Match_fun && (Match_stats || gTimer > 0));
	set_cvar_num("hnsm_hud4_busy", bHudBusy ? 1 : 0);

	if(gTimer > 0 && !Match_fun)
	{
		if (!Match_fun)
		{
			new TimerMsg[192], customMsg[192], HudR, HudG, HudB, Float:HudX, Float:HudY;
			get_pcvar_string(gCvarMsgTimer, customMsg, charsmax(customMsg))
			GetHudColor(HudR, HudG, HudB)
			GetHudPosition(HudX, HudY)

			set_hudmessage(HudR, HudG, HudB, HudX, HudY, 0, 0.0, 1.5, 0.0, 0.0, HUDCHANNEL);
			for (new i = 1; i <= gMaxPlayers; i++)
			{
				if (!is_user_connected(i))
					continue;
				if (customMsg[0])
					copy(TimerMsg, charsmax(TimerMsg), customMsg);
				else if (!LookupLangKey(TimerMsg, charsmax(TimerMsg), "MATCH_MSG_TIMER", i))
					copy(TimerMsg, charsmax(TimerMsg), "MATCH_MSG_TIMER");
				show_hudmessage(i, "%i %s", gTimer, TimerMsg);
			}
		}

		if(get_pcvar_num(gCvarTimer) <= 30)
		{
			switch(GetVoiceType())
			{
				case 1: client_cmd(0, "spk vox/%s.wav", gCounterSounds[gTimer])
				case 2: client_cmd(0, "spk fvox/%s", gCounterSounds[gTimer]);
			}
		}

		for(new i = 1; i <= gMaxPlayers; i++)
		{
			if(get_user_team(i) == 2 && is_user_alive(i))
			{
				FadeScreen(i, 1)
				set_pev(i, pev_flags, pev(i, pev_flags) | FL_FROZEN)
				set_pev(i, pev_velocity, Float:{0.0,0.0,0.0})
			}
		}
	}

	else if(gTimer == 0 && !Match_fun)
	{
		if(get_pcvar_num(gCvarTimer) > 0)
		{
			if (!Match_fun)
			{
				new TimesUpMsg[192], customMsg[192], HudR, HudG, HudB, Float:HudX, Float:HudY;
				get_pcvar_string(gCvarMsgTimesUp, customMsg, charsmax(customMsg))
				GetHudColor(HudR, HudG, HudB)
				GetHudPosition(HudX, HudY)

				set_hudmessage(HudR, HudG, HudB, HudX, HudY, 0, 0.0, 2.0, 0.0, 0.0, HUDCHANNEL);
				for (new i = 1; i <= gMaxPlayers; i++)
				{
					if (!is_user_connected(i))
						continue;
					if (customMsg[0])
						copy(TimesUpMsg, charsmax(TimesUpMsg), customMsg);
					else if (!LookupLangKey(TimesUpMsg, charsmax(TimesUpMsg), "MATCH_MSG_TIMESUP", i))
						copy(TimesUpMsg, charsmax(TimesUpMsg), "MATCH_MSG_TIMESUP");
					show_hudmessage(i, "%s", TimesUpMsg);
				}
			}

			for(new i = 1; i <= gMaxPlayers; i++)
			{
				if(get_user_team(i) == 2 && is_user_alive(i))
				{
					FadeScreen(i, 0)
					set_pev(i, pev_flags, pev(i, pev_flags) & ~FL_FROZEN);
				}
			}
		}

		if(gSlash == 0)
			ColorChat(0, BLUE, "[HNS] Seekers have lost %d rounds in a row, they can now use slash!", get_pcvar_num(gCvarSlash))
	}

	if (g_bPhaseLive)
		g_iRoundElapsed++;
	if (!Match_fun)
		gTimer--;
	set_pev(entid, pev_nextthink, get_gametime() + 1.0);
	return PLUGIN_HANDLED;
}

GetVoiceType()
{
	new Type[5]
	get_pcvar_string(gCvarVoice, Type, 4)

	if(equal(Type, "vox"))
		return 1;

	else if(equal(Type, "fvox"))
		return 2;

	return 0;
}

FadeScreen(id, amount)
{
	new Red, Green, Blue, Alpha
	GetFadeColor(Red, Green, Blue, Alpha)

	message_begin(MSG_ONE, gMsgScreenFade, {0, 0, 0}, id);
	write_short(1 << amount * 15);
	write_short(1 << amount * 15);
	write_short(1 << 12);
	write_byte(Red);
	write_byte(Green);
	write_byte(Blue);
	write_byte(Alpha);
	message_end();
}

RemoveEntities()
{
	for(new i; i < sizeof gEntityClassNames; i++)
	{
		new ent;

		while((ent = engfunc(EngFunc_FindEntityByString, ent, "classname", gEntityClassNames[i])) != 0)
		{
			if(!pev_valid(ent) || ent == gHostage)
				continue;

			else
				engfunc(EngFunc_RemoveEntity, ent);
		}
	}
}

FireState(old, neu)
{
	if (!g_fwdState)
		return;
	new ret;
	ExecuteForward(g_fwdState, ret, old, neu);
}

AnnounceRound(kind)
{
	if (!g_bPhaseLive || !g_fwdRoundEnd)
		return;
	new winner = (kind == 2) ? RosterOnSide(HSIDE_CT) : RosterOnSide(HSIDE_T);
	new ret;
	ExecuteForward(g_fwdRoundEnd, ret, g_iMatchRound, winner, kind != 2, g_iRoundElapsed);
}

CancelMix(id, bool:silent = false)
{
	if (!Match_stats && !g_bPhaseLive)
	{
		if (id > 0 && is_user_connected(id))
			hnsm_say_prefix(id, prefix, "MATCH_NOT_STARTED");
		return 0;
	}

	remove_task(228);
	g_bMixClosed = true;
	new old = g_bPaused ? HS_PAUSED : (g_bPhaseLive ? HS_LIVE : HS_WAIT);
	Match_stats = false;
	HnsmCamApply(false);
	Match_fun = (get_cvar_num("hnsm_train_mode") != 0);
	Match_stats_bp = false;
	gTimer = g_iPauseTimer;
	g_iPauseTimer = 0;
	g_bPaused = false;
	ClearPauseHold();
	g_bPhaseLive = false;
	gCountCTScore = 0;
	gCountTScore = 0;
	SgSettle(HT_NONE);
	ApplyIdleModeCvars();
	new ret;
	if (g_fwdMatchEnd)
		ExecuteForward(g_fwdMatchEnd, ret, HT_NONE, false);
	FireState(old, HS_IDLE);
	server_cmd("mp_freezetime 0");
	SafeRestart();

	if (!silent)
	{
		if (id > 0 && is_user_connected(id))
		{
			new name[32];
			get_user_name(id, name, charsmax(name));
			hnsm_say_prefix(0, prefix, "MATCH_END_BY", name);
		}
		else
			hnsm_say_prefix(0, prefix, "MATCH_END_ADMIN");
	}
	return 1;
}

CloseMix()
{
	if (g_bMixClosed || (!Match_stats && !g_bPhaseLive))
		return;
	g_bMixClosed = true;
	new old = g_bPaused ? HS_PAUSED : (g_bPhaseLive ? HS_LIVE : HS_WAIT);
	new winner = HT_NONE;
	new need = g_WinCount;
	if (need < 1)
		need = get_pcvar_num(gCvarWinCount);
	if (need > 0 && gCountCTScore >= need)
		winner = RosterOnSide(HSIDE_CT);
	else if (need > 0 && gCountTScore >= need)
		winner = RosterOnSide(HSIDE_T);
	Match_stats = false;
	HnsmCamApply(false);
	Match_fun = (get_cvar_num("hnsm_train_mode") != 0);
	Match_stats_bp = false;
	gTimer = g_iPauseTimer;
	g_iPauseTimer = 0;
	g_bPaused = false;
	ClearPauseHold();
	g_bPhaseLive = false;
	ApplyIdleModeCvars();
	if (get_cvar_num("hnsm_signup_autosettle"))
		SgSettle(winner);
	else
		SgSettleAbort(winner);
	new ret;
	if (g_fwdMatchEnd)
		ExecuteForward(g_fwdMatchEnd, ret, winner, false);
	FireState(old, HS_IDLE);
}

AssignRosters()
{
	g_iSideMap[HT_A] = HSIDE_CT;
	g_iSideMap[HT_B] = HSIDE_T;
	for (new i = 1; i <= gMaxPlayers; i++)
	{
		if (!is_user_connected(i))
		{
			g_iRoster[i] = HT_NONE;
			continue;
		}
		switch (get_user_team(i))
		{
			case 2: g_iRoster[i] = HT_A;
			case 1: g_iRoster[i] = HT_B;
			default: g_iRoster[i] = HT_NONE;
		}
	}
}

RosterOnSide(side)
{
	if (g_iSideMap[HT_A] == side)
		return HT_A;
	if (g_iSideMap[HT_B] == side)
		return HT_B;
	return HT_NONE;
}

bool:IsUserBanned(id)
{
	if (id < 1 || id > MaxClients || !is_user_connected(id))
		return false;
	new auth[40];
	get_user_authid(id, auth, charsmax(auth));
	if (!auth[0])
		get_user_name(id, auth, charsmax(auth));
	new slot = BanFind(auth);
	if (slot < 0)
		return false;
	if (g_iBanExp[slot] > 0 && g_iBanExp[slot] <= get_systime())
	{
		g_szBanAuth[slot][0] = 0;
		return false;
	}
	return true;
}

BanFind(const auth[])
{
	for (new i = 0; i < sizeof g_szBanAuth; i++)
	{
		if (!auth[0])
		{
			if (!g_szBanAuth[i][0])
				return i;
		}
		else if (equal(g_szBanAuth[i], auth))
			return i;
	}
	return -1;
}

#include <hnsm/match_natives.otc>
#include <hnsm/match_hook.otc>
#include <hnsm/match_live.otc>
#include <hnsm/match_signup.otc>
#include <hnsm/match_signup_menu.otc>
#include <hnsm/match_menu.otc>
#include <hnsm/match_kind.otc>
#include <hnsm/match_kind_settle.otc>
#include <hnsm/match_hub.otc>
#include <hnsm/match_voice.otc>
#include <hnsm/match_camera.otc>
