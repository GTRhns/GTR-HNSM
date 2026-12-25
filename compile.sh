#!/bin/sh
# Compile the HNSM plugins with an AMXX scripting directory:
#   ./compile.sh /path/to/amxmodx/scripting
set -e
SCR="${1:-.}"
HERE="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$SCR/compiled" "$SCR/include"
cp -f "$HERE"/scripting/include/*.inc "$SCR/include/"
rm -rf "$SCR/include/hnsm"
cp -a "$HERE"/scripting/include/hnsm "$SCR/include/"
for p in hnsm_match hnsm_training hnsm_stats hnsm_social hnsm_tools hnsm_staff hnsm_prefog hnsm_spawn hnsm_fly hnsm_semiclip HnsPlayerAdmin hnsm_aibot; do
  cp -f "$HERE/scripting/$p.sma" "$SCR/"
  (cd "$SCR" && ./amxxpc "$p.sma" -o"compiled/$p.amxx")
done
echo "Done: see $SCR/compiled/"
