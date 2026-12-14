#!/bin/sh
# Installs creds-keeper and starts it. Run from a checkout (`sh keeper/install.sh`)
# or straight from the web :
#   curl -fsSL https://raw.githubusercontent.com/meitogi/devcontainer-sandbox/master/keeper/install.sh | sh
#
# PREFIX          where to install ; default ~/.local (the program goes to $PREFIX/bin)
# KEEPER_URL      where to fetch the program when it is not beside this script
# KEEPER_NO_START=1  install only
set -eu

PREFIX="${PREFIX:-$HOME/.local}"
KEEPER_URL="${KEEPER_URL:-https://raw.githubusercontent.com/meitogi/devcontainer-sandbox/master/keeper/creds-keeper}"
BIN="$PREFIX/bin"

command -v python3 >/dev/null 2>&1 || { echo "creds-keeper needs python3 (3.8 or later), and none is on the PATH." >&2; exit 1; }
command -v claude >/dev/null 2>&1 || echo "Note : no \`claude\` on the PATH yet — the keeper refreshes through Claude Code, install it before the first refresh is due."

mkdir -p "$BIN"
here=$(dirname "$0")
if [ -f "$here/creds-keeper" ]; then
  cp "$here/creds-keeper" "$BIN/creds-keeper.new"
elif command -v curl >/dev/null 2>&1; then
  curl -fsSL "$KEEPER_URL" -o "$BIN/creds-keeper.new"
else
  wget -qO "$BIN/creds-keeper.new" "$KEEPER_URL"
fi
python3 -c 'import ast,sys; ast.parse(open(sys.argv[1]).read())' "$BIN/creds-keeper.new" || { rm -f "$BIN/creds-keeper.new"; echo "The download is not the program — nothing installed." >&2; exit 1; }
chmod 755 "$BIN/creds-keeper.new"
mv -f "$BIN/creds-keeper.new" "$BIN/creds-keeper"
echo "✓ creds-keeper installed at $BIN/creds-keeper"
case ":$PATH:" in *":$BIN:"*) ;; *) echo "  $BIN is not on your PATH : add it, or call the program by its full path." ;; esac

[ "${KEEPER_NO_START:-0}" = 1 ] && exit 0
"$BIN/creds-keeper" stop >/dev/null 2>&1 || true
"$BIN/creds-keeper" start
echo
"$BIN/creds-keeper" status
echo
echo "It runs until this machine (or container) stops. To start it again by itself, add this line"
echo "to whatever runs at start — a devcontainer's postStartCommand, a login script, cron's @reboot :"
echo "  $BIN/creds-keeper start"
