#!/usr/bin/env bash
# Durable install for twitter-cli on hosts where the package normally lives
# inside a managed "tools store" venv that gets re-provisioned and wipes any
# pip-installed package inside it.
#
# Concretely: Hermes ships a digest-pinned, *versioned* python under
# ~/.hermes/tools/python-3.14.x+<date>-linux-arm64/ (declared in
# ~/.hermes/tools/facts.json). On `hermes update`, a digest mismatch, or a new
# install-dir owner, that directory is re-extracted and anything you
# `pip install`ed into it (twitter-cli + its in-tree CT-bootstrap patch) is
# lost. That is the "venv reset" bug.
#
# This script installs twitter-cli into a PERSISTENT venv that lives OUTSIDE
# the managed store, and wires a self-healing launcher so a broken/absent
# venv repairs itself on the next `twitter` call. Idempotent — run it any
# time. The launcher can call it to self-heal.
set -euo pipefail

FORK="${TWITTER_CLI_FORK:-git+https://github.com/misterdas/twitter-cli.git}"
VENV="${TWITTER_CLI_VENV:-$HOME/.venvs/twitter-cli}"
LAUNCHER="${TWITTER_CLI_LAUNCHER:-$HOME/.local/bin/twitter}"
SHARE="$HOME/.local/share/twitter-cli"

# 1) persistent venv (plain system python3, NOT a Hermes-managed tool).
if [ ! -x "$VENV/bin/python" ]; then
  python3 -m venv "$VENV"
fi

# 2) force-install the fork WITH deps. A hard-reset venv is empty, so we must
#    pull click/browser-cookie3/xclienttransaction/etc. --no-deps would leave
#    the binary dead on first run.
"$VENV/bin/python" -m pip install --upgrade pip >/dev/null
"$VENV/bin/python" -m pip install --force-reinstall "$FORK"

# 3) persist a copy of this script for the launcher's self-heal path.
mkdir -p "$SHARE"
cp "$0" "$SHARE/recover.sh"
chmod +x "$SHARE/recover.sh"

# 4) self-healing launcher: if the persistent venv is gone, recover, then run.
mkdir -p "$(dirname "$LAUNCHER")"
cat > "$LAUNCHER" <<'EOF'
#!/usr/bin/env bash
V="$HOME/.venvs/twitter-cli/bin/twitter"
if [ ! -d "$HOME/.venvs/twitter-cli" ] || [ ! -x "$V" ]; then
  bash "$HOME/.local/share/twitter-cli/recover.sh" >/dev/null 2>&1 || true
fi
exec "$V" "$@"
EOF
chmod +x "$LAUNCHER"

echo "twitter-cli durable install complete."
echo "  persistent venv:  $VENV"
echo "  launcher:         $LAUNCHER (self-heals via $SHARE/recover.sh)"
echo "  note: PATH must list ~/.local/bin before the Hermes tools venv so"
echo "        'twitter' resolves to this launcher, not the managed one."
