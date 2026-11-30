// Runs flows/lib.js plus one flow in a Browserbase cloud browser over CDP.
// argv: origin name libFile flowFile. Needs BROWSERBASE_API_KEY (verify.sh injects it with doppler run).
// The flow sees the same globals as in `aside repl`: V, openTab, closeTab, sleep, and a page with
// evaluate, setViewportSize, emulateMedia, reload and screenshot. Everything it prints goes to stdout.
import { readFileSync } from "node:fs";

const [origin, name, libFile, flowFile] = process.argv.slice(2);
const api = "https://api.browserbase.com/v1/sessions";
const headers = { "X-BB-API-Key": process.env.BROWSERBASE_API_KEY, "Content-Type": "application/json" };
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

const connect = (url) =>
  new Promise((resolve, reject) => {
    const ws = new WebSocket(url);
    const pending = new Map();
    const listeners = new Set();
    let nextId = 0;
    ws.onerror = () => reject(new Error("CDP connection to the Browserbase session failed"));
    ws.onclose = () => pending.forEach(({ reject }) => reject(new Error("CDP connection closed")));
    ws.onmessage = ({ data }) => {
      const msg = JSON.parse(data);
      if (msg.id === undefined) return listeners.forEach((listen) => listen(msg));
      const call = pending.get(msg.id);
      pending.delete(msg.id);
      if (msg.error) call.reject(new Error(`${call.method}: ${msg.error.message}`));
      else call.resolve(msg.result);
    };
    ws.onopen = () =>
      resolve({
        send: (method, params = {}, sessionId) =>
          new Promise((resolve, reject) => {
            const id = ++nextId;
            pending.set(id, { resolve, reject, method });
            ws.send(JSON.stringify({ id, method, params, sessionId }));
          }),
        once: (method, sessionId) =>
          new Promise((resolve) => {
            const listen = (msg) => {
              if (msg.method !== method || msg.sessionId !== sessionId) return;
              listeners.delete(listen);
              resolve(msg.params);
            };
            listeners.add(listen);
          }),
        close: () => ws.close(),
      });
  });

const createPage = async (cdp) => {
  const { targetInfos } = await cdp.send("Target.getTargets");
  const { targetId } = targetInfos.find((t) => t.type === "page");
  const { sessionId } = await cdp.send("Target.attachToTarget", { targetId, flatten: true });
  const send = (method, params) => cdp.send(method, params, sessionId);
  await send("Page.enable");
  const load = async (navigate) => {
    const loaded = cdp.once("Page.loadEventFired", sessionId);
    await navigate();
    await loaded;
  };
  return {
    targetId,
    goto: (url) => load(() => send("Page.navigate", { url })),
    reload: () => load(() => send("Page.reload")),
    evaluate: async (fn, arg) => {
      const { result, exceptionDetails } = await send("Runtime.evaluate", {
        expression: `(${fn})(${JSON.stringify(arg)})`,
        awaitPromise: true,
        returnByValue: true,
      });
      if (exceptionDetails) throw new Error(exceptionDetails.exception?.description ?? exceptionDetails.text);
      return result.value;
    },
    setViewportSize: ({ width, height }) =>
      send("Emulation.setDeviceMetricsOverride", { width, height, deviceScaleFactor: 1, mobile: false }),
    emulateMedia: ({ colorScheme }) =>
      send("Emulation.setEmulatedMedia", { features: [{ name: "prefers-color-scheme", value: colorScheme ?? "" }] }),
    screenshot: async ({ fullPage } = {}) => {
      const { cssContentSize: size } = await send("Page.getLayoutMetrics");
      const clip = fullPage ? { x: 0, y: 0, width: size.width, height: size.height, scale: 1 } : undefined;
      const { data } = await send("Page.captureScreenshot", { format: "png", clip, captureBeyondViewport: fullPage === true });
      return Buffer.from(data, "base64");
    },
  };
};

const res = await fetch(api, {
  method: "POST",
  headers,
  body: JSON.stringify({ timeout: 300, browserSettings: { viewport: { width: 1440, height: 900 }, recordSession: false } }),
});
if (!res.ok) {
  console.log(`FAILED: Browserbase session not created (HTTP ${res.status})`);
  process.exit(1);
}
const session = await res.json();
console.log(`step: Browserbase session ${session.id} for flow ${name}`);
let cdp;
try {
  cdp = await connect(session.connectUrl);
  const page = await createPage(cdp);
  const openTab = async (url) => {
    await page.goto(url);
    return page;
  };
  const closeTab = async () => {};
  const code = `${readFileSync(libFile, "utf8")}\n${readFileSync(flowFile, "utf8")}`;
  const AsyncFunction = Object.getPrototypeOf(async function () {}).constructor;
  await new AsyncFunction("V", "openTab", "closeTab", "sleep", code)({ origin, name }, openTab, closeTab, sleep);
} catch (error) {
  console.log(`FAILED: ${String(error?.message ?? error)}`);
} finally {
  cdp?.close();
  await fetch(`${api}/${session.id}`, { method: "POST", headers, body: JSON.stringify({ status: "REQUEST_RELEASE" }) })
    .then((r) => console.log(`step: Browserbase session ${session.id} released (HTTP ${r.status})`))
    .catch(() => console.log(`step: Browserbase session ${session.id} release request failed`));
}
