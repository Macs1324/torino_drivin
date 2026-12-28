C=$HOME/.cache/torinosimulator/db
t() { local s=$(date +%s); BLOOD_DB=$C/T$1 timeout 280 blood test $2 > /tmp/claude-1000/s/421153787305/scratchpad/t.$2.log 2>&1; echo "[$2] exit $? in $(( $(date +%s)-s )) s: $(tail -1 /tmp/claude-1000/s/421153787305/scratchpad/t.$2.log)"; }
( t 1 contract; t 1 gpuabi; t 1 world; t 1 cook.city ) & ( t 2 vehicle; t 2 sound ) & ( t 3 traffic; t 3 rules ) & ( t 4 front; t 4 render; t 4 cook.mesh; t 4 cook.asset ) &
wait
