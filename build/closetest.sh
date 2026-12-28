#!/usr/bin/env bash
# build/closetest.sh: new game by keys, drive, close the window; a save must be there. Uses the private copy I3.
cd /home/macs/Code/torinosimulator; O=captures/w3-int/close-$(date +%H%M%S); mkdir -p $O/ctl; S=/tmp/claude-1000/s/421153787305/scratchpad
BIN=build/w2/I3/ws/build/torino WITH=$S/closekeys.sh SECS=110 bash build/nest.sh $S/none.jsonl $O --script "" --profile $PWD/$O/profile --control $PWD/$O/ctl > $O/sum.txt 2>&1; echo "exit $?"
tail -n 5 $O/sum.txt; cat $O/with.log; /run/current-system/sw/bin/ls -la $O/profile
