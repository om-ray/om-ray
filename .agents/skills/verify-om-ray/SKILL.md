---
name: verify-om-ray
description: Prove a change to Om's GitHub profile README (om-ray) the way a visitor sees it. Renders README.md with GitHub's own /markdown API, serves it through a Cloudflare quick tunnel, and drives it in a Browserbase cloud browser at 1440 and 390 in light and dark, checking the hero splash, the link buttons and their theme variants, with screenshots. Use before calling any README, asset or link change done.
---

# Verify om-ray

```sh
V=.agents/skills/verify-om-ray/verify.sh
$V run              # up, drive every flow in flows/, down; exit 0 only if every flow printed FLOW_OK and sent shots back
$V up               # render, serve it on 127.0.0.1:4811, open a dev-tunnel to it, doctor
$V drive profile.js # one flow; writes .verify/shots/profile/
$V bash <slug>      # one charter from features/*.md, run by Aside's own agent on om-mac
$V down             # stop the tunnel and the preview by their recorded PIDs
```

## Rules

- Browse and screenshot in Browserbase through `drive`. Aside is the fallback, for the `bash` charters and for anything Browserbase can't do. Never a local Playwright, Puppeteer, headless Chromium, gstack browse or the T3 preview.
- Bind the server to loopback and expose it only through `dev-tunnel`. Serve only the rendered README and its assets.
- `drive` reads the Browserbase key through `doppler run`. Never print it.
- Stop the preview and tunnel with `down`. Never kill by name or port, and never `pkill cloudflared`.
