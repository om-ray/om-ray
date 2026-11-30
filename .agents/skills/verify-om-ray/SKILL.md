---
name: verify-om-ray
description: Prove a change to Om's GitHub profile README (om-ray) the way a visitor sees it. Renders README.md with GitHub's own /markdown API, serves it through a Cloudflare quick tunnel, and drives it in a Browserbase cloud browser at 1440 and 390 in light and dark, checking the hero splash, the three link buttons and their theme variants, with screenshots. Use before calling any README, asset or link change done.
---

# Verify om-ray

## Read first

Everything goes through `verify.sh` in this folder. The features it proves are in [features/README.md](features/README.md), one file per feature with its proof and charters. This skill follows the shape of e2e's `create-verification-skill` (see the sibling e2e skill), but drives Browserbase over CDP instead of an e2e engine. Om allows no local Playwright, Puppeteer or headless Chromium, so `e2e mcp`, `e2e run` and `e2e explore` are not used here. It runs on contabo-one or contabo-two, which have `gh`, `doppler`, `cloudflared` and `~/.agents/skills/browserbase/`.

```sh
V=.agents/skills/verify-om-ray/verify.sh
$V run              # up, drive every flow in flows/, down; exit 0 only if every flow printed FLOW_OK and sent shots back
$V up               # render, serve it on 127.0.0.1:4811, open a dev-tunnel to it, doctor
$V drive profile.js # one flow; writes .verify/shots/profile/
$V bash <slug>      # one charter from features/*.md, run by Aside's own agent on om-mac
$V down             # stop the tunnel and the preview by their recorded PIDs
```

## Launch

`render` posts README.md to GitHub's `/markdown` API (`gh api`, gfm, context `om-ray/om-ray`) and wraps the HTML in `github-markdown-css` 5.8.1 at GitHub's 896px column, with GitHub's dark background under `prefers-color-scheme: dark`. It copies every tracked asset beside it, so relative `src` and `srcset` paths resolve as they do on github.com. It needs `gh` signed in.

`up` starts `python3 -m http.server 4811 --bind 127.0.0.1` on `.verify/site/` and opens a quick tunnel to it with `~/.agents/skills/browserbase/dev-tunnel`, because the cloud browser can't reach loopback. Om: "i think we should move testing away from loclahost anyways, cloudflare try tunnels are better". Anyone with the tunnel URL can read the preview, which is fine: it is the public README and its assets, with no secrets. The server PID, tunnel PID and URL go in `.verify/preview/`. It refuses to start when 4811 already answers.

## Doctor

`$V doctor` is read-only. It checks that the recorded PIDs are this skill's server on 4811 and its `cloudflared` quick tunnel, that the tunnel's `/` answers 200 with the `data-verify-readme` article, and that the README hash it serves matches the worktree's. `STALE` means you edited README.md after `up`: run `down` and `up`. `drive` and `bash` run doctor first.

## Drive

`drive <flow>` runs `browserbase.mjs` under `doppler run` (the Browserbase key from `contabo-two/dev`, never printed). It creates a Browserbase session, attaches to its page over CDP, runs `flows/lib.js` + the flow with `V = { origin, name }` on the tunnel URL, and releases the session when the flow ends. Its `page` has `evaluate`, `setViewportSize` and `emulateMedia` (CDP `Emulation.setDeviceMetricsOverride` and `Emulation.setEmulatedMedia`), `reload` and full-page `screenshot`. `shot()` prints each PNG as numbered base64 chunks ending in `#` (`SHOT_PNG <name> i/n <data>#`), and `shots.mjs` rejoins them into `.verify/shots/<flow>/<name>`. It also strips the `[ok | Nms]` status text `aside repl` puts inside long lines, for a flow run by hand in Aside. `shots.test.mjs` pins that. `drive` fails unless the flow printed `FLOW_OK` and every shot it announced arrived whole.

`lib.js` opens one tab on the preview, gives the flow a 105s budget, and always closes its tab. It provides `check` (stops the flow), `softCheck` (logs `<kind> FAILED` and fails the flow at the end, so one bug never hides the next), `until`, and `shot(name)` (waits for every image, then sends a full-page PNG back over stdout).

`profile.js` checks at 1440 and 390: the hero links to omray.dev, its alt text, that it decodes and spans the column, that both hero WebPs are animated, the three link buttons' hrefs, alt text and 44px height, that each has a tap area of at least 44x44px and opens from all four edges of its image, that neighbouring tap areas are at least 8px apart, that they sit on one row at 390, no horizontal scroll, and that all eight theme assets decode. Then it forces `light` and `dark` with `page.emulateMedia` and reloads. `<picture>` picks its source at load, so without the reload it keeps the old variant. It checks that every image shows that theme's file.

To add a flow, copy `profile.js`, wrap the body in `await run(async () => { ... })`, name shots `NN-what.png`, and add or update its feature file.

## Evidence

Each flow keeps `.verify/shots/<flow>/run.log` (header with time, git head, README hash) and its `NN-what.png` shots, `zz-failure.png` on failure. Charters keep `.verify/bugbash/<slug>/run.log`. `down` keeps both. Open every screenshot before you claim a pass. It must show the hero and the three buttons readable, in the theme its name says, with nothing covering them. A verdict counts only from a run whose header shows the PR's head with no uncommitted changes.

The preview shows what GitHub's renderer outputs, not github.com's page chrome. On github.com the `themed-picture` element follows the GitHub theme setting, and here it follows `prefers-color-scheme`. The checks cover both cases because they force each scheme.

## Bug bash

Each feature file ends in `Charters`, one line each as `slug|target|persona|charter`, where the target is `aside-1440` or `aside-390`. Charters stay on Aside because they need an agent that explores on its own, which Browserbase's CLI and the flows don't have. `$V bash <slug>` hands that charter to Aside's own agent (`aside exec`) over `ssh om-mac` on the tunnel URL, tells it to stay in one tab and end with a Findings list, and logs it to `.verify/bugbash/<slug>/run.log`. A finding is a bug only once a flow check or a lint rule fails on it.

## Cleanup

`$V down` stops the tunnel with `dev-tunnel stop <pid>` and kills the server PID, each only after checking its command line is this skill's, then deletes `.verify/preview/`. `browserbase.mjs` releases its Browserbase session even when the flow fails. `down` keeps `.verify/shots/` and `.verify/bugbash/`. Never kill by name or port, and never `pkill cloudflared`.

## Rules

- Browse and screenshot in Browserbase through `drive`. Aside is the fallback, for the `bash` charters and for anything Browserbase can't do. Never a local Playwright, Puppeteer, headless Chromium, gstack browse or the T3 preview.
- Bind the server to loopback and expose it only through `dev-tunnel`. Serve only the rendered README and its assets.
- Every issue a run finds gets a lint rule in `lint-rules/` or a check in a flow.
