#if defined _hns_gc_included
  #endinput
#endif
#define _hns_gc_included

/**
 * ============================================================
 *  ICGB 金币存储接口
 * ------------------------------------------------------------
 *  提供方: HnsMatchSql.sma -> hns_gc_sql_* (MySQL 连接成功且迁移完成后注册)
 *
 *  只走新版原子事务接口，不提供本地 vault 兜底，也不提供旧绝对值 set/add 接口。
 *  全新余额修改使用 hns_gc_sql_credit / debit / reserve /
 *  settle / refund（txid 幂等，异步结果通过 hns_gc_txn_result 回调）。
 *
 *  回调监听插件需要定义:
 *  public hns_gc_txn_result(iStatus, iBalance, const szTxid[], iData)
 *
 *  状态值:
 *    HNS_GC_TXN_OK           1   成功（重复提交同一 txid 也返回 OK）
 *    HNS_GC_TXN_INSUFFICIENT -1  扣款/冻结余额不足
 *    HNS_GC_TXN_CONFLICT     -2  txid 参数或结算目标冲突
 *    HNS_GC_TXN_NOT_FOUND    -3  原交易不存在
 *    HNS_GC_TXN_STATE        -4  当前状态不允许该操作
 *    HNS_GC_TXN_SQL_ERROR    -5  SQL 执行/连接失败
 *    HNS_GC_TXN_INVALID      -6  参数无效
 * ============================================================
 */

#define HNS_GC_TXN_OK            1
#define HNS_GC_TXN_INSUFFICIENT -1
#define HNS_GC_TXN_CONFLICT     -2
#define HNS_GC_TXN_NOT_FOUND    -3
#define HNS_GC_TXN_STATE        -4
#define HNS_GC_TXN_SQL_ERROR    -5
#define HNS_GC_TXN_INVALID      -6

// ---- SQL 提供方 natives (可选, 由 HnsMatchSql 提供) ----
// 不再 #pragma reqlib: 无 SQL 时插件仍能加载，但余额操作会失败返回，不回退本地。
native hns_gc_sql_available();
native hns_gc_sql_get(id);
native bool:hns_gc_sql_loaded(id);

// 原子事务 API: 返回 1 表示已入队, 最终结果通过 hns_gc_txn_result 回调。
native hns_gc_sql_credit(const szTxid[], const szSteam[], iAmount, const szRef[], iData);
native hns_gc_sql_debit(const szTxid[], const szSteam[], iAmount, const szRef[], iData);
native hns_gc_sql_reserve(const szTxid[], const szSteam[], iAmount, const szRef[], iData);
native hns_gc_sql_settle(const szTxid[], const szSteam[], iPayout, const szRef[], iData);
native hns_gc_sql_refund(const szTxid[], const szRef[], iData);

native hns_hudcolor_get(id, &r, &g, &b);
native hns_hudcolor_set(id, r, g, b);
native hns_speccolor_get(id, &r, &g, &b);
native hns_speccolor_set(id, r, g, b);

/* 当前是否走 SQL 存储 (SQL 真正可用 -> true)
 * 注意: 必须用 LibraryExists 检测库是否加载, get_func_id 只能
 *       找到本插件的 public 函数, 检测不到其他插件注册的 native。 */
stock bool:hns_gc_is_sql() {
	if (LibraryExists("hns_gc_sql", LibType_Library))
		return bool:hns_gc_sql_available();
	return false;
}

/* 当前是否有可用提供方 (严格 SQL-only，不回退本地 vault) */
stock bool:hns_gc_available() {
	return hns_gc_is_sql();
}

/* 这个玩家的余额是否已经从库里读出来。
 * 没读出来时 get 会返回 0, 不允许据此覆盖或扣款。 */
stock bool:hns_gc_player_ready(id) {
	return hns_gc_is_sql() && bool:hns_gc_sql_loaded(id);
}

/* 读取玩家 ICGB 余额 (无提供方或未加载时返回 0) */
stock hns_gc_get_player(id) {
	if (!hns_gc_player_ready(id))
		return 0;
	return hns_gc_sql_get(id);
}

stock hns_gc_make_txid(const szPrefix[], szOut[], iLen) {
	new szPort[12];
	get_cvar_string("hostport", szPort, charsmax(szPort));
	if (!szPort[0])
		copy(szPort, charsmax(szPort), "0");
	formatex(szOut, iLen, "%s:%s:%d:%d:%d", szPrefix, szPort, get_systime(), random_num(100000, 999999), random_num(1000, 9999));
}

stock hns_gc_credit_player(id, const szTxid[], iAmount, const szRef[], iData = 0) {
	if (!hns_gc_is_sql())
		return 0;
	new szSteam[MAX_AUTHID_LENGTH];
	get_user_authid(id, szSteam, charsmax(szSteam));
	if (!szSteam[0])
		return 0;
	return hns_gc_sql_credit(szTxid, szSteam, iAmount, szRef, iData);
}

stock hns_gc_debit_player(id, const szTxid[], iAmount, const szRef[], iData = 0) {
	if (!hns_gc_is_sql())
		return 0;
	new szSteam[MAX_AUTHID_LENGTH];
	get_user_authid(id, szSteam, charsmax(szSteam));
	if (!szSteam[0])
		return 0;
	return hns_gc_sql_debit(szTxid, szSteam, iAmount, szRef, iData);
}

stock hns_gc_reserve_player(id, const szTxid[], iAmount, const szRef[], iData = 0) {
	if (!hns_gc_is_sql())
		return 0;
	new szSteam[MAX_AUTHID_LENGTH];
	get_user_authid(id, szSteam, charsmax(szSteam));
	if (!szSteam[0])
		return 0;
	return hns_gc_sql_reserve(szTxid, szSteam, iAmount, szRef, iData);
}

stock hns_gc_credit_steam(const szSteam[], const szTxid[], iAmount, const szRef[], iData = 0) {
	if (!hns_gc_is_sql())
		return 0;
	return hns_gc_sql_credit(szTxid, szSteam, iAmount, szRef, iData);
}

stock hns_gc_debit_steam(const szSteam[], const szTxid[], iAmount, const szRef[], iData = 0) {
	if (!hns_gc_is_sql())
		return 0;
	return hns_gc_sql_debit(szTxid, szSteam, iAmount, szRef, iData);
}

stock hns_gc_reserve_steam(const szSteam[], const szTxid[], iAmount, const szRef[], iData = 0) {
	if (!hns_gc_is_sql())
		return 0;
	return hns_gc_sql_reserve(szTxid, szSteam, iAmount, szRef, iData);
}

stock hns_gc_settle(const szTxid[], const szCreditSteam[], iPayout, const szRef[], iData = 0) {
	if (!hns_gc_is_sql())
		return 0;
	return hns_gc_sql_settle(szTxid, szCreditSteam, iPayout, szRef, iData);
}

stock hns_gc_refund(const szTxid[], const szRef[], iData = 0) {
	if (!hns_gc_is_sql())
		return 0;
	return hns_gc_sql_refund(szTxid, szRef, iData);
}
