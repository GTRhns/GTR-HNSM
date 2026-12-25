#if defined _hnsm_training_included
	#endinput
#endif
#define _hnsm_training_included

#include <amxmodx>

#if !defined HNSM_TRAIN_PLUGIN
	#pragma reqlib hnsm_train
#endif

native bool:hnsm_train_allowed();
native bool:hnsm_train_is_noclip(id);
native hnsm_train_set_noclip(id, bool:on);
native hnsm_train_save(id);
native hnsm_train_load(id);
native hnsm_train_respawn(id);
native hnsm_train_nade(id, bool:flash);
native hnsm_train_hook_press(id);
native hnsm_train_hook_release(id);
