// OpenCode <-> Petdex Desktop v0.10.x bridge.
// Petdex v0.10 API: POST /bubble {session_id, agent, status, summary}.
// The bridge keeps ONE card (fixed session id) so the old multi-card text
// overlap bug never appears; the active-agent count lives in the summary.
import { mkdirSync, readFileSync, readdirSync, statSync, unlinkSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { basename, join } from "node:path";

const PETDEX = "http://127.0.0.1:7777";
const TOKEN_PATH = join(homedir(), ".petdex", "runtime", "update-token");
const CONFIG_PATH = join(homedir(), ".petdex", "opencode-pets", "config.json");
const ACTIVE_DIR = join(homedir(), ".petdex", "opencode-pets", "active");
const ACTIVE_TTL_MS = 180000;
const SESSION_ID = "opencode-pets";

const DEFAULT_PHRASES = {
  start: ["Погнали."],
  thinking: ["Думаю…", "Ещё немного…"],
  tool: [
    "{action}", "{action} — погнали",
    "Читаю {file}", "Смотрю {file}",
    "Вызываю {tool}", "{tool} в работе",
    "Запускаю {cmd}", "Команда: {cmd}",
    "Ищу {pattern}", "Поиск: {pattern}",
    "Работаю в {project}", "Проект: {project}",
  ],
  done: ["Готово.", "Сделано.", "Агентов в работе: {count}", "Ещё заняты: {count}"],
  error: ["Ошибка: {error}", "Сбой в {tool}: {error}", "Не вышло: {error}"],
};

const DEFAULT_CONFIG = {
  enabled: true,
  showCount: true,
  phrases: DEFAULT_PHRASES,
};

function loadConfig() {
  try {
    const raw = readFileSync(CONFIG_PATH, "utf8").replace(/^\uFEFF/, "");
    const parsed = JSON.parse(raw);
    return {
      enabled: parsed.enabled !== false,
      showCount: parsed.showCount !== false,
      phrases: { ...DEFAULT_PHRASES, ...(parsed.phrases || {}) },
    };
  } catch {
    return DEFAULT_CONFIG;
  }
}

function readToken() {
  try {
    return readFileSync(TOKEN_PATH, "utf8").trim();
  } catch {
    return "";
  }
}

function sessionKey(sessionId) {
  return String(sessionId || "unknown")
    .replace(/[^A-Za-z0-9_.-]/g, "_")
    .slice(0, 120);
}

function touchSession(sessionId) {
  if (!sessionId) return;
  try {
    mkdirSync(ACTIVE_DIR, { recursive: true });
    writeFileSync(
      join(ACTIVE_DIR, sessionKey(sessionId) + ".json"),
      JSON.stringify({ sessionId: String(sessionId), updatedAt: Date.now() }),
      "utf8"
    );
  } catch {
    // Registry is best-effort; a read-only home must not break the agent.
  }
}

function dropSession(sessionId) {
  if (!sessionId) return;
  try {
    unlinkSync(join(ACTIVE_DIR, sessionKey(sessionId) + ".json"));
  } catch {}
}

function activeSessionCount() {
  try {
    const now = Date.now();
    let count = 0;
    for (const name of readdirSync(ACTIVE_DIR)) {
      if (!name.endsWith(".json")) continue;
      const path = join(ACTIVE_DIR, name);
      try {
        const stat = statSync(path);
        if (now - stat.mtimeMs > ACTIVE_TTL_MS) {
          unlinkSync(path);
          continue;
        }
        count++;
      } catch {}
    }
    return count;
  } catch {
    return 0;
  }
}

function pick(list) {
  if (!Array.isArray(list) || list.length === 0) return "";
  return list[Math.floor(Math.random() * list.length)];
}

function circled(n) {
  const chars = "①②③④⑤⑥⑦⑧⑨⑩⑪⑫⑬⑭⑮⑯⑰⑱⑲⑳";
  return n >= 1 && n <= 20 ? chars[n - 1] : `(${n})`;
}

function render(template, vars) {
  return String(template || "").replace(/\{(\w+)\}/g, (match, key) => {
    const value = vars[key];
    return value === undefined || value === null ? "" : String(value);
  });
}

function clip(text, max = 48) {
  const s = String(text || "").replace(/\s+/g, " ").trim();
  return s.length <= max ? s : s.slice(0, max - 1) + "…";
}

function toolVars(toolName, input) {
  const name = String(toolName || "tool");
  const file = input?.file_path || input?.filePath || input?.path || "";
  const cmd = input?.command || "";
  const pattern = input?.pattern || "";
  const url = input?.url || "";
  const query = input?.query || "";
  let action = name;

  switch (name.toLowerCase()) {
    case "read":
      action = `читаю ${clip(basename(file || "файл"), 32)}`;
      break;
    case "edit":
    case "multiedit":
      action = `правлю ${clip(basename(file || "файл"), 32)}`;
      break;
    case "write":
      action = `пишу ${clip(basename(file || "файл"), 32)}`;
      break;
    case "bash":
    case "shell":
      action = `запускаю ${clip(cmd.split(/\s+/)[0] || "команду", 24)}`;
      break;
    case "grep":
      action = `ищу ${clip(pattern || "по файлам", 28)}`;
      break;
    case "glob":
      action = `смотрю ${clip(pattern || "файлы", 28)}`;
      break;
    case "webfetch":
      action = `открываю ${clip(url || "веб", 40)}`;
      break;
    case "websearch":
      action = `ищу в сети ${clip(query, 28)}`;
      break;
    case "task":
    case "agent":
      action = "зову субагента";
      break;
    default:
      action = `вызываю ${clip(name, 28)}`;
  }

  return {
    tool: name,
    action,
    file: clip(basename(file || ""), 40),
    cmd: clip(cmd, 40),
    pattern: clip(pattern, 28),
    url: clip(url, 48),
  };
}

function signal(ms) {
  return typeof AbortSignal !== "undefined" && AbortSignal.timeout
    ? AbortSignal.timeout(ms)
    : undefined;
}

async function post(path, body, token) {
  try {
    await fetch(PETDEX + path, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-Petdex-Update-Token": token,
      },
      body: JSON.stringify(body),
      signal: signal(400),
    });
  } catch {
    // Petdex is offline: never make the agent wait for a mascot.
  }
}

async function readBubbles() {
  try {
    const response = await fetch(PETDEX + "/state", { signal: signal(400) });
    if (!response.ok) return [];
    const data = await response.json();
    return Array.isArray(data?.bubbles) ? data.bubbles : [];
  } catch {
    return [];
  }
}

function createPetdex({ cwd }) {
  const busy = new Set();
  const lastDone = new Map();
  const project = cwd ? basename(cwd) : "OpenCode";
  let lastCleanup = 0;

  // Petdex v0.10 renders every session as its own card and does not offset the
  // text per card, so two cards overlap. Keep exactly one card: ours.
  async function cleanup(token, force = false) {
    const now = Date.now();
    if (!force && now - lastCleanup < 3000) return;
    lastCleanup = now;
    for (const bubble of await readBubbles()) {
      const id = bubble?.session_id;
      if (!id || id === SESSION_ID) continue;
      await post("/bubble", { dismiss: true, session_id: id }, token);
    }
  }

  async function send({ status, text }) {
    const config = loadConfig();
    if (!config.enabled) return;
    const token = readToken();
    if (!token) return;

    let summary = text || "";
    const count = activeSessionCount();
    if (summary && config.showCount && count > 1) {
      summary += ` · ${circled(count)}`;
    }

    await cleanup(token);
    await post(
      "/bubble",
      { session_id: SESSION_ID, agent: "opencode", status, summary },
      token
    );
  }

  function phrase(event, vars) {
    const config = loadConfig();
    if (!config.enabled) return "";
    return render(pick(config.phrases[event] || DEFAULT_PHRASES[event] || []), {
      ...vars,
      project,
    });
  }

  async function start() {
    const token = readToken();
    if (token) await cleanup(token, true);
  }

  async function tool(phase, toolName, input, sessionId) {
    if (!sessionId) return;
    const first = phase === "before" && !busy.has(sessionId);
    if (phase === "before") busy.add(sessionId);
    touchSession(sessionId);
    const vars = toolVars(toolName, input);
    const event = phase === "before" ? (first ? "start" : "tool") : "thinking";
    await send({ status: "running", text: phrase(event, vars) });
  }

  async function done(sessionId) {
    if (!sessionId) return;
    const now = Date.now();
    if (now - (lastDone.get(sessionId) || 0) < 1500) return;
    lastDone.set(sessionId, now);
    busy.delete(sessionId);
    dropSession(sessionId);
    await send({
      status: "completed",
      text: phrase("done", { count: activeSessionCount() }),
    });
    const token = readToken();
    if (token) await cleanup(token, true);
  }

  async function failed(sessionId, error) {
    if (!sessionId) return;
    busy.delete(sessionId);
    dropSession(sessionId);
    const message = error?.message || error?.name || error || "без деталей";
    await send({
      status: "failed",
      text: phrase("error", { error: clip(message, 60) }),
    });
  }

  async function stop() {
    const token = readToken();
    if (!token) return;
    await post(
      "/bubble",
      { session_id: SESSION_ID, agent: "opencode", status: "idle", summary: "" },
      token
    );
  }

  function forget(sessionId) {
    if (sessionId) {
      busy.delete(sessionId);
      dropSession(sessionId);
    }
  }

  return { start, tool, done, failed, stop, forget };
}

function eventSessionId(event) {
  return (
    event?.data?.sessionID ||
    event?.properties?.sessionID ||
    event?.properties?.info?.id ||
    null
  );
}

function eventError(event) {
  const error = event?.data?.error || event?.properties?.error;
  return error?.message || error?.name || error || "";
}

// V2 plugin API: hooks register on the context, events arrive as one stream.
async function setup(ctx) {
  const directory = ctx.location?.directory;
  const petdex = createPetdex({ cwd: directory });
  void petdex.start();

  await ctx.tool.hook("execute.before", (event) =>
    petdex.tool("before", event.tool, event.input, event.sessionID)
  );
  await ctx.tool.hook("execute.after", (event) =>
    petdex.tool("after", event.tool, event.input, event.sessionID)
  );

  const sessionDirectories = new Map();
  async function ownsSession(event, sessionID) {
    if (!directory) return true;
    const eventDirectory = event?.location?.directory;
    if (eventDirectory) return eventDirectory === directory;
    if (!sessionDirectories.has(sessionID)) {
      try {
        const session = await ctx.session.get({ sessionID });
        const sessionDirectory = session?.location?.directory;
        if (sessionDirectory) sessionDirectories.set(sessionID, sessionDirectory);
      } catch {
        // Unknown owner: keep the event rather than drop it.
      }
    }
    const owner = sessionDirectories.get(sessionID);
    return !owner || owner === directory;
  }

  const controller = new AbortController();
  void (async () => {
    for await (const event of ctx.event.subscribe({ signal: controller.signal })) {
      const sessionId = eventSessionId(event);
      if (!sessionId) continue;
      if (!(await ownsSession(event, sessionId))) continue;
      if (event.type === "session.idle" || event.type === "session.execution.succeeded") {
        await petdex.done(sessionId);
      } else if (event.type === "session.execution.failed") {
        await petdex.failed(sessionId, eventError(event));
      } else if (event.type === "session.deleted") {
        petdex.forget(sessionId);
      }
    }
  })().catch(() => {
    // Stream closed or aborted: the agent should not notice.
  });

  return () => {
    void petdex.stop();
    controller.abort();
  };
}

// V1 plugin API, kept for older OpenCode builds.
async function server() {
  const petdex = createPetdex({ cwd: process.cwd() });
  void petdex.start();

  return {
    "tool.execute.before": async (input, output) =>
      petdex.tool("before", input.tool, output.args, input.sessionID),
    "tool.execute.after": async (input) =>
      petdex.tool("after", input.tool, input.args, input.sessionID),
    event: async ({ event }) => {
      const sessionId = eventSessionId(event);
      if (!sessionId) return;
      if (event.type === "session.idle") {
        await petdex.done(sessionId);
      } else if (event.type === "session.error") {
        await petdex.failed(sessionId, eventError(event));
      } else if (event.type === "session.deleted") {
        petdex.forget(sessionId);
      }
    },
  };
}

export default { id: "opencode-pets", setup, server };
