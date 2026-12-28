# Sourced by every script here, from any folder and on any machine: finds the checkout, enters the dev shell, puts the GPU guard first.
export TORINO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$TORINO_ROOT" || exit 1
if [ -z "${TORINO_DEVSHELL:-}" ]; then
  env=build/devenv.sh
  if [ ! -s $env ] || [ flake.nix -nt $env ] || [ flake.lock -nt $env ] || [ -n "$(find nix -newer $env -print -quit)" ]; then
    nix print-dev-env > $env.new && mv $env.new $env || { echo "the dev shell does not build" >&2; exit 1; }
  fi
  source $env >/dev/null 2>&1
fi
case ":$PATH:" in *":$TORINO_ROOT/build/guard/bin:"*) ;; *) export PATH="$TORINO_ROOT/build/guard/bin:$PATH" ;; esac
[ -e build/gpu.lock ] || touch build/gpu.lock
