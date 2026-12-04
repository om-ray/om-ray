#!/usr/bin/env bash
# Render README.md with GitHub's renderer, serve it through a quick tunnel, drive it in Browserbase. See SKILL.md.
#   verify.sh render           write .verify/site/ (index.html from GitHub's /markdown API, plus tracked assets)
#   verify.sh up               render, serve the site on 127.0.0.1:$PORT, open a dev-tunnel to it, run doctor
#   verify.sh doctor           does the tunnel serve this worktree's current render?
#   verify.sh drive <flow.js>  run a flow in a Browserbase browser; shots and run.log land in .verify/shots/<flow>/
#   verify.sh bash <slug>      hand one feature-map charter to Aside's own agent on om-mac, on the tunnel URL
#   verify.sh down             stop the tunnel and the preview server by their recorded PIDs
#   verify.sh run              up, drive every flow, down
set -euo pipefail

SKILL="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
WT="$(cd "$SKILL/../../.." && pwd -P)"
[[ -f "$WT/README.md" && -f "$WT/AGENTS.md" ]] || { echo "verify: $WT is not the om-ray repo" >&2; exit 1; }
OUT="$WT/.verify"
SITE="$OUT/site"
SHOTS="$OUT/shots"
PREVIEW="$OUT/preview"
PORT=4811
BB="$HOME/.agents/skills/browserbase"
BB_KEY=(doppler run -p contabo-two -c dev --only-secrets BROWSERBASE_API_KEY --)
ASIDE='export PATH=$HOME/.local/bin:/opt/homebrew/bin:$PATH; aside'

die() { echo "verify: $*" >&2; exit 1; }
need() {
  local tool
  for tool in "$@"; do command -v "$tool" >/dev/null || die "$tool is not installed here; run on contabo-one or contabo-two"; done
  [[ -x "$BB/dev-tunnel" ]] || die "$BB/dev-tunnel is missing; run on contabo-one or contabo-two"
}

cmd_render() {
  need gh
  rm -rf "$SITE"; mkdir -p "$SITE"
  local body
  body="$(gh api /markdown -f mode=gfm -f context=om-ray/om-ray -F text=@"$WT/README.md")" \
    || die "GitHub's /markdown API failed; is gh signed in? (gh auth status)"
  {
    cat <<'HTML'
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>om-ray README preview</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/github-markdown-css/5.8.1/github-markdown.min.css">
<style>
  body { margin: 0; background: #ffffff; }
  @media (prefers-color-scheme: dark) { body { background: #0d1117; } }
  .markdown-body { box-sizing: border-box; max-width: 896px; margin: 0 auto; padding: 32px 16px; }
</style>
</head>
<body>
<article class="markdown-body" data-verify-readme>
HTML
    echo "$body"
    echo '</article>'
    echo '</body>'
    echo '</html>'
  } > "$SITE/index.html"
  (cd "$WT" && git ls-files -z --cached --others --exclude-standard \
    | grep -zvE '^(\.|node_modules/|lint-rules/|scripts/)|\.md$|^package(-lock)?\.json$' \
    | xargs -0 -r cp --parents -t "$SITE")
  sha256sum "$WT/README.md" | cut -d' ' -f1 > "$SITE/.readme-sha"
  echo "rendered $SITE ($(find "$SITE" -type f | wc -l) files)"
}

recorded() { cat "$PREVIEW/$1" 2>/dev/null || true; }
server_ours() {
  local pid="$1"
  [[ -n "$pid" ]] && ps -o command= -p "$pid" 2>/dev/null | grep -q "http.server $PORT --bind 127.0.0.1 --directory $SITE$"
}
tunnel_ours() {
  local pid="$1"
  [[ -n "$pid" ]] && ps -o command= -p "$pid" 2>/dev/null | grep -q "cloudflared tunnel --no-autoupdate --url http://127.0.0.1:$PORT$"
}

cmd_up() {
  need gh python3 node curl
  local pid; pid="$(recorded server.pid)"
  if server_ours "$pid"; then die "a preview is already running (pid $pid); run down first"; fi
  if curl -s -o /dev/null -m 3 "http://127.0.0.1:$PORT/"; then die "port $PORT answers but is not this skill's server; nothing started"; fi
  cmd_render
  rm -rf "$PREVIEW"; mkdir -p "$PREVIEW"
  nohup python3 -m http.server "$PORT" --bind 127.0.0.1 --directory "$SITE" > "$PREVIEW/server.log" 2>&1 < /dev/null &
  echo $! > "$PREVIEW/server.pid"
  for _ in $(seq 20); do curl -s -o /dev/null -m 2 "http://127.0.0.1:$PORT/" && break; sleep 0.5; done
  local tunnel
  tunnel="$("$BB/dev-tunnel" "$PORT")" || die "dev-tunnel failed; run down"
  node -e 'const t = JSON.parse(process.argv[1]); console.log(t.url); console.error(t.pid)' "$tunnel" \
    > "$PREVIEW/url" 2> "$PREVIEW/tunnel.pid"
  cmd_doctor
}

cmd_doctor() {
  local pid tpid url page local_sha served_sha
  pid="$(recorded server.pid)"; tpid="$(recorded tunnel.pid)"; url="$(recorded url)"
  server_ours "$pid" || die "no preview server of this skill (pid file: ${pid:-none}); run up"
  tunnel_ours "$tpid" || die "no dev-tunnel of this skill (pid file: ${tpid:-none}); run down and up"
  page="$(curl -s -m 10 -w '\n%{http_code}' "$url/")"
  [[ "${page##*$'\n'}" == 200 ]] || die "tunnel answered ${page##*$'\n'}"
  grep -q data-verify-readme <<<"$page" || die "tunnel page has no data-verify-readme article"
  local_sha="$(sha256sum "$WT/README.md" | cut -d' ' -f1)"
  served_sha="$(curl -s -m 10 "$url/.readme-sha")"
  [[ "$local_sha" == "$served_sha" ]] || die "preview is STALE: it serves README $served_sha, worktree has $local_sha; run down and up"
  echo "doctor ok: pid $pid serves 127.0.0.1:$PORT, tunnel pid $tpid serves it at $url, README ${local_sha:0:12} current"
}

cmd_drive() {
  local flow="$1" origin name out shots_ok=0
  [[ -f "$flow" ]] || flow="$SKILL/flows/$flow"
  [[ -f "$flow" ]] || die "no flow $1"
  need doppler node
  cmd_doctor >/dev/null
  origin="$(recorded url)"
  name="$(basename "$flow" .js)"
  out="$SHOTS/$name"; rm -rf "$out"; mkdir -p "$out"
  {
    echo "flow:   $name"
    echo "time:   $(date -Is)"
    echo "head:   $(git -C "$WT" rev-parse HEAD)$([[ -z "$(git -C "$WT" status --porcelain)" ]] || echo " (uncommitted changes)")"
    echo "readme: $(sha256sum "$WT/README.md" | cut -c1-12)"
  } > "$out/run.log"
  set +e
  timeout 150 "${BB_KEY[@]}" node "$SKILL/browserbase.mjs" "$origin" "$name" "$SKILL/flows/lib.js" "$flow" 2>&1 \
    | node "$SKILL/shots.mjs" "$out"
  set -e
  compgen -G "$out/*.png" >/dev/null && shots_ok=1
  ! grep -q '^shot incomplete:' "$out/run.log" || shots_ok=0
  local announced
  while read -r announced; do
    grep -qx "shot saved: $announced" "$out/run.log" || { echo "shot never arrived: $announced" | tee -a "$out/run.log"; shots_ok=0; }
  done < <(sed -nE 's/^shot: ([A-Za-z0-9_-]+\.png)$/\1/p' "$out/run.log")
  { ((shots_ok)) && echo "screenshots: $out" || echo "a screenshot is missing or incomplete"; } | tee -a "$out/run.log"
  grep -qx 'FLOW_OK' "$out/run.log" || die "flow $name failed; see $out/run.log"
  ((shots_ok)) || die "flow $name passed but a screenshot is missing or incomplete; see $out/run.log"
}

cmd_bash() {
  local slug="$1" line charter url out
  line="$(grep -h "^$slug|" "$SKILL"/features/*.md | head -1)"
  [[ -n "$line" ]] || die "no charter $slug in features/"
  charter="$(cut -d'|' -f4- <<<"$line")"
  cmd_doctor >/dev/null
  url="$(recorded url)"
  out="$OUT/bugbash/$slug"; mkdir -p "$out"
  echo "charter: $line" > "$out/run.log"
  timeout 600 ssh -o ConnectTimeout=10 om-mac "$ASIDE exec $(printf '%q' "$charter Work only in one new tab at $url/ and close it when done. Do not open any other site. End with a list titled Findings, one line each, or 'Findings: none'.")" 2>&1 | tee -a "$out/run.log"
  echo "bug bash log: $out/run.log"
}

cmd_down() {
  local pid tpid
  tpid="$(recorded tunnel.pid)"
  if tunnel_ours "$tpid"; then "$BB/dev-tunnel" stop "$tpid"; else echo "no dev-tunnel of this skill running"; fi
  pid="$(recorded server.pid)"
  if server_ours "$pid"; then kill "$pid"; echo "stopped preview pid $pid"; else echo "no preview server of this skill running"; fi
  rm -rf "$PREVIEW"
  echo "evidence kept in $SHOTS"
}

cmd_run() {
  cmd_up
  local rc=0 flow
  for flow in "$SKILL"/flows/*.js; do
    [[ "$(basename "$flow")" == lib.js ]] && continue
    (cmd_drive "$flow") || rc=1
  done
  cmd_down
  return $rc
}

case "${1:-}" in
  render) cmd_render ;;
  up) cmd_up ;;
  doctor) cmd_doctor ;;
  drive) cmd_drive "${2:?flow}" ;;
  bash) cmd_bash "${2:?charter slug}" ;;
  down) cmd_down ;;
  run) cmd_run ;;
  *) sed -n '2,9p' "$0"; exit 2 ;;
esac
