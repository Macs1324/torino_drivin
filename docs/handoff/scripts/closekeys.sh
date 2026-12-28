o=$1; mkdir -p $o/ctl; sleep 6
cat > $o/ctl/in.jsonl <<'J'
{"id":1,"do":"wait","until":"ui.screen == Title","timeout_ticks":2400}
{"id":2,"do":"wait","ticks":60}
{"id":3,"do":"key","key":"Return"}
{"id":4,"do":"wait","until":"ui.screen == Main","timeout_ticks":600}
{"id":5,"do":"wait","ticks":60}
{"id":6,"do":"key","key":"Return"}
{"id":7,"do":"wait","until":"ui.screen == Slots","timeout_ticks":600}
{"id":8,"do":"wait","ticks":60}
{"id":9,"do":"key","key":"Return"}
{"id":10,"do":"wait","until":"ui.screen == Drive","timeout_ticks":2400}
{"id":11,"do":"wait","ticks":240}
{"id":12,"do":"key","key":"W","hold_ticks":360}
{"id":13,"do":"wait","ticks":480}
{"id":14,"do":"dump","name":"before_close"}
J
for i in $(seq 60); do grep -q '"id":14' $o/ctl/out.jsonl 2>/dev/null && break; sleep 1; done
cat $o/ctl/out.jsonl; swaymsg '[title=".*"] kill'; sleep 3
