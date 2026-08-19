#!/usr/bin/env bash
# LocalPipe GTM Engine — one-command setup.
#   ./scripts/setup.sh            interactive: prompts for your API key
#   LOCALPIPE_API_KEY=lp_... ./scripts/setup.sh    non-interactive
set -uo pipefail
cd "$(dirname "$0")/.."

bold=$'\033[1m'; dim=$'\033[2m'; green=$'\033[32m'; red=$'\033[31m'; yellow=$'\033[33m'; off=$'\033[0m'
say()  { printf "%s\n" "$*"; }
ok()   { printf "  ${green}OK${off}  %s\n" "$*"; }
bad()  { printf "  ${red}XX${off}  %s\n" "$*"; }
warn() { printf "  ${yellow}!!${off}  %s\n" "$*"; }

say ""
say "${bold}LocalPipe GTM Engine — setup${off}"
say ""

# ── 1. Python ──────────────────────────────────────────────────────────────
PY=""
for c in python3 python; do
  if command -v "$c" >/dev/null 2>&1; then
    if "$c" -c 'import sys; raise SystemExit(0 if sys.version_info >= (3,8) else 1)' 2>/dev/null; then
      PY="$c"; break
    fi
  fi
done
if [ -z "$PY" ]; then
  bad "Python 3.8+ not found."
  say ""
  say "     macOS:   brew install python3      (or https://www.python.org/downloads/)"
  say "     Ubuntu:  sudo apt install python3"
  say "     Windows: https://www.python.org/downloads/  (check 'Add to PATH')"
  say ""
  exit 1
fi
ok "python  $($PY -V 2>&1)"

# No pip install step: the engine is standard library only, by design.
ok "deps    none required (Python standard library only)"

# ── 2. API key ─────────────────────────────────────────────────────────────
if [ ! -f .env ]; then
  cp .env.example .env
  ok "created .env from .env.example"
fi

CURRENT_KEY="$(grep -E '^LOCALPIPE_API_KEY=' .env 2>/dev/null | tail -1 | cut -d= -f2- | tr -d "\"' " || true)"

if [ -n "${LOCALPIPE_API_KEY:-}" ]; then
  KEY="$LOCALPIPE_API_KEY"
elif [ -n "$CURRENT_KEY" ] && [ "$CURRENT_KEY" != "lp_paste_your_key_here" ]; then
  KEY="$CURRENT_KEY"
  ok "found an API key already in .env"
else
  say ""
  say "  ${bold}You need a LocalPipe API key.${off}  It takes about a minute:"
  say ""
  say "    1. Go to  ${bold}https://localpipe.io${off}  and create an account"
  say "    2. Open the ${bold}Dashboard${off} → ${bold}API Keys${off}"
  say "    3. Create a key and copy it (it starts with ${dim}lp_${off})"
  say ""
  if [ -t 0 ]; then
    printf "  Paste your key here (or press Enter to skip): "
    read -r KEY
  else
    KEY=""
  fi
fi

if [ -n "${KEY:-}" ]; then
  case "$KEY" in
    lp_*) : ;;
    *) warn "that key doesn't start with 'lp_' — saving it anyway, but double-check it" ;;
  esac
  # Rewrite the key line in place, preserving the rest of .env.
  "$PY" - "$KEY" <<'PYEOF'
import sys, pathlib
key = sys.argv[1].strip()
p = pathlib.Path(".env")
lines = p.read_text().splitlines()
out, replaced = [], False
for line in lines:
    if line.startswith("LOCALPIPE_API_KEY="):
        out.append(f"LOCALPIPE_API_KEY={key}")
        replaced = True
    else:
        out.append(line)
if not replaced:
    out.append(f"LOCALPIPE_API_KEY={key}")
p.write_text("\n".join(out) + "\n")
PYEOF
  chmod 600 .env 2>/dev/null || true
  ok "saved your key to .env  ${dim}(gitignored, chmod 600)${off}"
else
  warn "no key set yet — add it to .env when you have one, then re-run this script"
fi

# ── 3. Verify ──────────────────────────────────────────────────────────────
say ""
say "${bold}Running doctor...${off}"
"$PY" engine/lp.py doctor
DOCTOR=$?

if [ $DOCTOR -eq 0 ]; then
  say "${bold}You're set.${off} Open Claude Code in this folder and just ask:"
  say ""
  say "    ${dim}\"Find me every med spa in Scottsdale with 4+ stars and get owner emails\"${off}"
  say ""
  say "  Or run it yourself:"
  say ""
  say "    $PY engine/lp.py plan jobs/examples/01-austin-plumbers.json"
  say ""
fi
exit $DOCTOR
