#!/usr/bin/env bash
# build/nest.sh SCRIPT OUTDIR [args]: a run of the game in a window of a private, invisible sway desktop, behind the GPU lock.
# The real Wayland path (swapchain, pacing, focus, hiding) without touching the user's screen, which may be locked.
# BIN=path, SECS=limit (at most 200), RES=WxH or full, MODE=WxH@HzHz of the pretended screen, WITH=script run beside the game: it gets OUTDIR
# and may use swaymsg. SOUND=dummy (default) or private: an own PipeWire with a null sink; its pid is in $PWPID for WITH.
r=/home/macs/Code/torinosimulator; cd "$r" || exit 1
source build/devenv.sh >/dev/null 2>&1; export PATH="$r/build/guard/bin:$PATH"
nx=github:NixOS/nixpkgs/c555305170f8bdcc9d420912c04cdf3d6d61d08c
export PATH="$(nix build --no-link --print-out-paths $nx#sway-unwrapped $nx#wtype $nx#pipewire $nx#wireplumber $nx#pulseaudio 2>/dev/null | sed 's|$|/bin|' | paste -sd:):$PATH"
[ -n "${EXE:-}" ] && EXE=$(realpath "$EXE")
s=$(realpath "$1"); mkdir -p "$2"; o=$(realpath "$2"); shift 2
[ -n "${WITH:-}" ] && WITH=$(realpath "$WITH")
b=$(realpath "${BIN:-build/torino}"); cd "${b%/build/*}" || exit 1
secs=${SECS:-90}; [ "$secs" -gt 200 ] && secs=200
if [ "${RES:-full}" = full ]; then size=(); else size=(--window "$RES"); fi
run=$(mktemp -d /tmp/torino-nest.XXXXXX); chmod 700 "$run"
{ echo "output HEADLESS-1 mode --custom ${MODE:-2560x1440@60Hz}"; echo 'default_border none'; echo 'focus_on_window_activation focus'; [ "${FLOAT:-0}" = 1 ] && echo 'for_window [title="Sotto i portici"] floating enable'; echo "exec bash $run/go.sh"; } > "$run/config"
{ echo '#!/usr/bin/env bash'
  if [ "${SOUND:-dummy}" = private ]; then
    echo 'pipewire & export PWPID=$!; sleep 0.5; wireplumber & pipewire-pulse & sleep 1'
    echo 'pw-cli create-node adapter "{ factory.name=support.null-audio-sink node.name=torino-null media.class=Audio/Sink object.linger=true audio.position=[FL FR] }" ; sleep 1; pw-cli ls Node | grep -A8 torino-null'
    echo 'export SDL_AUDIO_DRIVER=pipewire'
  elif [ "${SOUND:-dummy}" = dummy ]; then echo 'export SDL_AUDIO_DRIVER=dummy'; fi
  [ -n "${WITH:-}" ] && printf 'timeout -k 2 %q bash %q %q > %q 2>&1 & w=$!\n' "$secs" "$WITH" "$o" "$o/with.log"
  printf 'timeout -k 5 %q %q ' "$secs" "$b"; printf '%q ' --data data/cooked --script "$s" --out "$o" "${size[@]}" "$@"; echo "> $o/run.log 2>&1"
  echo "echo \$? > $run/code; [ -n \"\${PWPID:-}\" ] && kill \$PWPID; [ -n \"\${w:-}\" ] && kill \$w; swaymsg exit"; } > "$run/go.sh"
flock -o -w 1500 /home/macs/Code/torinosimulator/build/gpu.lock env -u DISPLAY -u WAYLAND_DISPLAY -u NIRI_SOCKET -u DBUS_SESSION_BUS_ADDRESS XDG_RUNTIME_DIR="$run" WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_HEADLESS_OUTPUTS=1 timeout -k 5 $((secs + 20)) sway -c "$run/config" > "$o/sway.log" 2>&1
c=$?; [ -e "$run/code" ] && c=$(cat "$run/code"); tail -n 25 "$o/run.log"; rm -rf "$run"; exit "$c"
