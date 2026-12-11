import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { generateSystemPrompt } from "@openuidev/lang-core";

const __dirname = path.dirname(fileURLToPath(import.meta.url));

// -----------------------------------------------------------------------------
// Minimal .env loader (zero external deps, never logs secret values)
// -----------------------------------------------------------------------------
function loadDotEnv(filePath) {
  if (!fs.existsSync(filePath)) return;
  const raw = fs.readFileSync(filePath, "utf8");
  for (const line of raw.split(/\r?\n/)) {
    const trimmed = line.trim();
    if (!trimmed || trimmed.startsWith("#")) continue;
    const eq = trimmed.indexOf("=");
    if (eq <= 0) continue;
    const key = trimmed.slice(0, eq).trim();
    let val = trimmed.slice(eq + 1).trim();
    if (
      (val.startsWith('"') && val.endsWith('"')) ||
      (val.startsWith("'") && val.endsWith("'"))
    ) {
      val = val.slice(1, -1);
    }
    if (process.env[key] === undefined && val !== "") {
      process.env[key] = val;
    }
  }
}

loadDotEnv(path.join(__dirname, ".env"));
loadDotEnv(path.join(__dirname, ".env.local"));

const PORT = Number(process.env.PORT || 8787);
const HOST = process.env.HOST || "127.0.0.1";
const MAX_BODY_BYTES = 1_048_576; // 1 MiB
const DEFAULT_MOCK_CHUNK_SIZE = Math.max(1, Number(process.env.MOCK_CHUNK_SIZE || 20));
const DEFAULT_MOCK_DELAY_MS = Math.max(0, Number(process.env.MOCK_DELAY_MS || 18));

// -----------------------------------------------------------------------------
// Library Spec Loader & System Prompt Builder
// -----------------------------------------------------------------------------
const SPEC_CANDIDATES = [
  process.env.OPENUI_SPEC_PATH ? path.resolve(process.cwd(), process.env.OPENUI_SPEC_PATH) : null,
  path.join(__dirname, "..", "..", "openui-spec.json"),
  path.join(__dirname, "..", "openui-spec.json"),
  path.join(__dirname, "openui-spec.json"),
].filter(Boolean);

function loadLibrarySpec() {
  for (const candidate of SPEC_CANDIDATES) {
    if (fs.existsSync(candidate)) {
      try {
        const parsed = JSON.parse(fs.readFileSync(candidate, "utf8"));
        return { spec: parsed, specPath: candidate, loaded: true };
      } catch (err) {
        console.error(`[openui-server] Failed to parse spec at ${candidate}: ${err.message}`);
      }
    }
  }
  return { spec: null, specPath: null, loaded: false };
}

function resolveMode(requestedMode) {
  const req = typeof requestedMode === "string" ? requestedMode.trim().toLowerCase() : "auto";
  if (req === "mock") return "mock";
  if (req === "gateway" && process.env.THESYS_API_KEY) return "gateway";
  if (req === "openai" && process.env.OPENAI_API_KEY) return "openai";
  if (process.env.THESYS_API_KEY) return "gateway";
  if (process.env.OPENAI_API_KEY) return "openai";
  return "mock";
}

function isGatewayAutofixEnabled() {
  const raw = String(process.env.OPENUI_GATEWAY_AUTOFIX || "").trim().toLowerCase();
  return raw === "1" || raw === "true" || raw === "yes";
}

function buildSystemPrompt(specInfo, { useCloud = false, editMode = false } = {}) {
  const godotInstructions =
    "Respond strictly with valid OpenUI Lang statements targeting the Godot component library. " +
    "Never wrap output in markdown fences or prose.";
  const cloudEditSection = editMode
    ? "\n\n## Edit Mode\n" +
      "The runtime merges by statement name: same name = replace, new name = append.\n" +
      "Output ONLY statements that changed or are new. Everything else is kept automatically.\n" +
      "To remove a component, re-declare its parent without that component in the parent's children array.\n" +
      "Reuse existing statement names exactly and do not re-emit unchanged statements."
    : "";
  const cloudInstructions = godotInstructions + cloudEditSection;

  if (!specInfo.loaded || !specInfo.spec) {
    if (useCloud) {
      return generateSystemPrompt({ cloud: true, instructions: cloudInstructions });
    }
    return (
      "You are an AI assistant that responds using openui-lang, a declarative UI language. " +
      "Export openui-spec.json from Godot to enable full component schema prompting."
    );
  }

  if (useCloud) {
    return generateSystemPrompt({
      cloud: true,
      library: specInfo.spec,
      instructions: cloudInstructions,
    });
  }

  return generateSystemPrompt({
    library: specInfo.spec,
    promptOptions: {
      editMode: Boolean(editMode),
      bindings: true,
      builtinFunctions: true,
      toolCalls: Boolean(specInfo.spec.tools?.length),
      additionalRules: [
        "Always emit `root = ...` as the entry statement.",
        "Use positional arguments only — never named colon arguments.",
      ],
    },
  });
}

// -----------------------------------------------------------------------------
// Built-in Offline Mock OpenUI Lang Programs
// -----------------------------------------------------------------------------
const MOCK_SCENARIOS = {
  analytics: `root = Stack([hdr, kpis, tabs, note], "column", "l")
hdr = CardHeader("Q4 Revenue & Growth Analytics", "Live telemetry streamed to Godot 4")
kpis = Stack([m1, m2, m3], "row", "m")
m1 = Card([TextContent("Monthly Recurring Revenue", "small"), TextContent("$284.6K (+18.4%)", "large")])
m2 = Card([TextContent("Active Workspaces", "small"), TextContent("4,912 (+11.2%)", "large")])
m3 = Card([TextContent("Net Dollar Retention", "small"), TextContent("124.5%", "large")])
tabs = Tabs([tabRev, tabMix, tabRegions])
tabRev = TabItem("rev", "Revenue Trend", [revCard])
revCard = Card([CardHeader("MRR vs Target ($K)"), LineChart(["Jul", "Aug", "Sep", "Oct", "Nov", "Dec"], [Series("Actual", [198, 215, 232, 249, 268, 285]), Series("Target", [195, 210, 225, 240, 255, 270])], "natural", "Month", "$K")])
tabMix = TabItem("mix", "Plan Mix", [mixCard])
mixCard = Card([CardHeader("ARR by Tier"), PieChart([Slice("Enterprise", 54), Slice("Growth", 31), Slice("Starter", 15)], "donut")])
tabRegions = TabItem("reg", "Regional Table", [regTable])
regTable = Table([Col("Region", ["North America", "Europe", "APAC", "LATAM"]), Col("ARR", ["$1.42M", "$890K", "$610K", "$240K"]), Col("Growth", ["+21%", "+16%", "+28%", "+14%"])])
note = Callout("success", "Ahead of Q4 Plan", "Enterprise expansion exceeded forecast by $15K in December.")`,

  form: `$fullName = ""
$email = ""
$plan = "pro"
$seats = 5
root = Stack([card], "column", "l")
card = Card([hdr, bookingForm])
hdr = CardHeader("Workspace Onboarding", "Configure your team plan directly inside Godot")
bookingForm = Form("workspace_booking", buttonsRow, [nameField, emailField, planField, seatsField])
nameField = FormControl("Team Name", Input("team_name", "Acme Studios", "text", {required: true, minLength: 2}, $fullName), "Shown on invoices and shared dashboards")
emailField = FormControl("Work Email", Input("email", "ops@acme.dev", "email", {required: true, email: true}, $email))
planField = FormControl("Plan Tier", Select("plan", [SelectItem("starter", "Starter — $19/mo"), SelectItem("pro", "Pro — $49/mo"), SelectItem("enterprise", "Enterprise — Custom")], "Choose plan", null, $plan))
seatsField = FormControl("Team Seats (" + $seats + ")", Slider("seats", "continuous", 1, 50, 1, $seats))
buttonsRow = Buttons([resetBtn, submitBtn])
resetBtn = Button("Reset", @Reset($fullName, $email, $plan, $seats), "secondary")
submitBtn = Button("Create Workspace", @ToAssistant("Submit booking for " + $fullName + " (" + $plan + ", " + $seats + " seats)"), "primary")`,

  edit: `root = Stack([hdr, kpis, note], "column", "l")
hdr = CardHeader("Q1 Revised Forecast", "Complete standalone OpenUI Lang view with explicit root")
kpis = Stack([m1, m2, m3], "row", "m")
m1 = Card([TextContent("Monthly Recurring Revenue", "small"), TextContent("$312.0K (+22.1%)", "large")])
m2 = Card([TextContent("Active Workspaces", "small"), TextContent("5,340 (+14.8%)", "large")])
m3 = Card([TextContent("Net Dollar Retention", "small"), TextContent("128.0%", "large")])
note = Callout("info", "Forecast Updated", "Updated forecast targets and added Q1 projection.")`,

  editPatch: `note = Callout("info", "Incremental Patch Applied", "Updated forecast targets and added Q1 projection without remounting existing controls.")
kpis = Stack([m1, m2, m3], "row", "m")
m1 = Card([TextContent("Monthly Recurring Revenue", "small"), TextContent("$312.0K (+22.1%)", "large")])
m2 = Card([TextContent("Active Workspaces", "small"), TextContent("5,340 (+14.8%)", "large")])
m3 = Card([TextContent("Net Dollar Retention", "small"), TextContent("128.0%", "large")])`,

  tools: `$statusFilter = "all"
$newTitle = ""
tickets = Query("get_tickets", {status: $statusFilter}, {rows: [{id: "T-101", title: "Shader cache warm-up", status: "open", priority: "high"}, {id: "T-102", title: "Export Linux arm64", status: "resolved", priority: "medium"}, {id: "T-103", title: "SSE reconnect backoff", status: "open", priority: "high"}]})
createTicket = Mutation("create_ticket", {title: $newTitle})
filtered = $statusFilter == "all" ? tickets.rows : @Filter(tickets.rows, "status", "==", $statusFilter)
root = Stack([hdr, controls, summary, tbl, addCard], "column", "m")
hdr = CardHeader("Issue Tracker (Live Tool Queries)", "Reactive Query(), Mutation(), and @Filter/@Count")
controls = Stack([filterCtrl, refreshBtn], "row", "m")
filterCtrl = FormControl("Status", Select("status", [SelectItem("all", "All"), SelectItem("open", "Open"), SelectItem("in_progress", "In Progress"), SelectItem("resolved", "Resolved")], "Filter", null, $statusFilter))
refreshBtn = Button("Refresh", @Run(tickets), "secondary")
summary = TagBlock([Tag("Showing: " + @Count(filtered), "info"), Tag("Open: " + @Count(@Filter(tickets.rows, "status", "==", "open")), "warning")])
tbl = Table([Col("ID", filtered.id), Col("Title", filtered.title), Col("Status", filtered.status), Col("Priority", filtered.priority)])
addCard = Card([CardHeader("Quick Create"), Stack([Input("title", "Describe an issue...", "text", null, $newTitle), Button("Create Ticket", Action([@Run(createTicket), @Run(tickets), @Reset($newTitle)]), "primary")], "row", "s")])`,

  weather: `root = Stack([hero, chartCard, tags], "column", "m")
hero = Card([CardHeader("San Francisco — 19°C", "Partly Cloudy · Humidity 62% · Wind 14 km/h"), Callout("info", "Golden Hour", "Clear skies expected after 16:30 with mild coastal breeze.")])
chartCard = Card([CardHeader("Hourly Temperature (°C)"), AreaChart(["09:00", "12:00", "15:00", "18:00", "21:00", "00:00"], [Series("Temp °C", [14, 18, 21, 19, 15, 13])], "natural", "Time", "°C")])
tags = TagBlock([Tag("UV Index: 5", "warning"), Tag("AQI: 24 Good", "success"), Tag("Sunset 19:42", "purple")])`,

  showcase: `root = Stack([hero, metrics, chartCard, actions], "column", "l")
hero = Card([CardHeader("OpenUI for Godot 4", "Streaming Generative UI rendered natively with Godot Controls & _draw() charts"), Callout("info", "Connected to Mock SSE Server", "Set THESYS_API_KEY (OpenUI Gateway) or OPENAI_API_KEY in examples/server/.env to stream live LLM responses.")])
metrics = Stack([c1, c2, c3], "row", "m")
c1 = Card([TextContent("Parser Engine", "small"), TextContent("Pure GDScript", "large")])
c2 = Card([TextContent("Chart Rendering", "small"), TextContent("Native _draw()", "large")])
c3 = Card([TextContent("Transport", "small"), TextContent("Incremental SSE", "large")])
chartCard = Card([CardHeader("Frame Time Budget (ms)"), BarChart(["Parse", "Evaluate", "Reconcile", "Draw"], [Series("CPU ms", [0.4, 0.3, 0.5, 0.8])], "grouped", "Stage", "ms")])
actions = Buttons([btnAnalytics, btnForm, btnTools, btnWeather])
btnAnalytics = Button("Analytics Dashboard", @ToAssistant("Show an analytics dashboard"), "primary")
btnForm = Button("Interactive Form", @ToAssistant("Build a booking form"), "secondary")
btnTools = Button("Live Tool Queries", @ToAssistant("Show live tickets tools demo"), "secondary")
btnWeather = Button("Weather Forecast", @ToAssistant("Show weather forecast"), "tertiary")`,
};

function selectMockScenario(messages, rawPrompt, editMode = false) {
  if (editMode) {
    return { name: "edit_patch", code: MOCK_SCENARIOS.editPatch };
  }
  let text = typeof rawPrompt === "string" ? rawPrompt : "";
  if (Array.isArray(messages)) {
    for (let i = messages.length - 1; i >= 0; i--) {
      const m = messages[i];
      if (m && m.role === "user") {
        if (typeof m.content === "string") {
          text = m.content;
          break;
        }
        if (Array.isArray(m.content)) {
          text = m.content
            .map((p) => (typeof p === "string" ? p : p?.text || ""))
            .join(" ");
          break;
        }
      }
    }
  }
  const q = text.toLowerCase();
  if (/\b(edit|patch|update)\b/.test(q)) return { name: "edit", code: MOCK_SCENARIOS.edit };
  if (/\b(form|book|booking|register|signup|survey|onboard)\b/.test(q)) {
    return { name: "form", code: MOCK_SCENARIOS.form };
  }
  if (/\b(tool|tools|ticket|tickets|query|mutation|tracker|live)\b/.test(q)) {
    return { name: "tools", code: MOCK_SCENARIOS.tools };
  }
  if (/\b(weather|forecast|custom|temperature)\b/.test(q)) {
    return { name: "weather", code: MOCK_SCENARIOS.weather };
  }
  if (/\b(analytics|dashboard|revenue|chart|kpi|metrics|sales)\b/.test(q)) {
    return { name: "analytics", code: MOCK_SCENARIOS.analytics };
  }
  return { name: "showcase", code: MOCK_SCENARIOS.showcase };
}

// -----------------------------------------------------------------------------
// HTTP Helpers
// -----------------------------------------------------------------------------
function sendJson(res, status, payload) {
  const body = JSON.stringify(payload);
  res.writeHead(status, {
    "Content-Type": "application/json; charset=utf-8",
    "Content-Length": Buffer.byteLength(body),
    "Access-Control-Allow-Origin": "*",
  });
  res.end(body);
}

function readJsonBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let total = 0;
    req.on("data", (chunk) => {
      total += chunk.length;
      if (total > MAX_BODY_BYTES) {
        reject(Object.assign(new Error("Request body exceeds 1 MiB limit"), { status: 413 }));
        req.destroy();
        return;
      }
      chunks.push(chunk);
    });
    req.on("end", () => {
      const raw = Buffer.concat(chunks).toString("utf8").trim();
      if (!raw) return resolve({});
      try {
        const parsed = JSON.parse(raw);
        if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
          return reject(Object.assign(new Error("Request body must be a JSON object"), { status: 400 }));
        }
        resolve(parsed);
      } catch {
        reject(Object.assign(new Error("Invalid JSON body"), { status: 400 }));
      }
    });
    req.on("error", reject);
  });
}

function normalizeMessages(body) {
  const out = [];
  if (Array.isArray(body.messages)) {
    for (const m of body.messages) {
      if (!m || typeof m !== "object") continue;
      const role = typeof m.role === "string" ? m.role : "user";
      if (role === "system") continue; // Server owns the OpenUI system prompt
      if (typeof m.content === "string" || Array.isArray(m.content)) {
        out.push({ role, content: m.content });
      }
    }
  }
  if (out.length === 0 && typeof body.prompt === "string" && body.prompt.trim()) {
    out.push({ role: "user", content: body.prompt.trim() });
  }
  return out;
}

function writeSseHeaders(res) {
  res.writeHead(200, {
    "Content-Type": "text/event-stream; charset=utf-8",
    "Cache-Control": "no-cache, no-transform",
    Connection: "keep-alive",
    "X-Accel-Buffering": "no",
    "Access-Control-Allow-Origin": "*",
  });
}

async function handleMockStream(req, res, body) {
  const { code } = selectMockScenario(body.messages, body.prompt, Boolean(body.editMode));
  const chunkSize = Math.max(1, Math.min(256, Number(body.mockChunkSize ?? DEFAULT_MOCK_CHUNK_SIZE)));
  const delayMs = Math.max(0, Math.min(250, Number(body.mockDelayMs ?? DEFAULT_MOCK_DELAY_MS)));

  writeSseHeaders(res);
  let closed = false;
  res.on("close", () => {
    if (!res.writableEnded) closed = true;
  });

  // Stream Unicode-safe slices over real HTTP SSE
  const chars = Array.from(code);
  for (let i = 0; i < chars.length; i += chunkSize) {
    if (closed || res.writableEnded) return;
    const delta = chars.slice(i, i + chunkSize).join("");
    res.write(`data: ${JSON.stringify({ delta })}\n\n`);
    if (delayMs > 0) {
      await new Promise((r) => setTimeout(r, delayMs));
    }
  }

  if (!closed && !res.writableEnded) {
    res.write(`data: ${JSON.stringify({ done: true })}\n\n`);
    res.end();
  }
}

async function handleUpstreamStream(req, res, body, mode, specInfo) {
  const isGateway = mode === "gateway";
  const apiKey = isGateway ? process.env.THESYS_API_KEY : process.env.OPENAI_API_KEY;
  const baseUrl = (
    isGateway
      ? process.env.THESYS_BASE_URL || "https://api.thesys.dev/v1"
      : process.env.OPENAI_BASE_URL || "https://api.openai.com/v1"
  ).replace(/\/+$/, "");

  const defaultModel = isGateway
    ? process.env.OPENUI_MODEL || "google/gemini-4-neon-free"
    : process.env.OPENAI_MODEL || process.env.OPENUI_MODEL || "gpt-4o-mini";

  const model =
    typeof body.model === "string" && body.model.trim() ? body.model.trim() : defaultModel;
  const useCloud = isGateway && isGatewayAutofixEnabled();
  const systemHint =
    typeof body.systemHint === "string" && body.systemHint.trim()
      ? "\n\n## App Context\n" + body.systemHint.trim().slice(0, 4000)
      : "";
  const systemPrompt =
    buildSystemPrompt(specInfo, {
      useCloud,
      editMode: Boolean(body.editMode),
    }) + systemHint;

  const userMessages = normalizeMessages(body);
  if (userMessages.length === 0) {
    return sendJson(res, 400, {
      error: { message: "Provide `messages` array or `prompt` string.", type: "invalid_request_error", code: "missing_messages" },
    });
  }

  const abortController = new AbortController();
  res.on("close", () => {
    if (!res.writableEnded) abortController.abort();
  });

  let upstream;
  try {
    upstream = await fetch(`${baseUrl}/chat/completions`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Accept: "text/event-stream",
        Authorization: `Bearer ${apiKey}`,
      },
      body: JSON.stringify({
        model,
        messages: [{ role: "system", content: systemPrompt }, ...userMessages],
        stream: true,
      }),
      signal: abortController.signal,
    });
  } catch (err) {
    if (abortController.signal.aborted) return;
    return sendJson(res, 502, {
      error: {
        message: `Upstream connection failed: ${err.message}`,
        type: "upstream_error",
        code: "upstream_unreachable",
      },
    });
  }

  if (!upstream.ok) {
    const errText = await upstream.text().catch(() => "");
    let parsedErr = null;
    try {
      parsedErr = JSON.parse(errText);
    } catch {
      parsedErr = null;
    }
    if (parsedErr && typeof parsedErr === "object" && parsedErr.error) {
      return sendJson(res, upstream.status, parsedErr);
    }
    return sendJson(res, upstream.status, {
      error: {
        message: errText.slice(0, 400) || `Upstream returned HTTP ${upstream.status}`,
        type: "upstream_error",
        code: `upstream_${upstream.status}`,
      },
    });
  }

  writeSseHeaders(res);

  if (!upstream.body) {
    res.write("data: [DONE]\n\n");
    res.end();
    return;
  }

  const reader = upstream.body.getReader();
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      if (res.writableEnded) {
        abortController.abort();
        break;
      }
      if (value && value.byteLength > 0) {
        res.write(Buffer.from(value));
      }
    }
  } catch (err) {
    if (!abortController.signal.aborted && !res.writableEnded) {
      res.write(
        `\n\ndata: ${JSON.stringify({
          error: {
            message: err.message || "Upstream stream interrupted",
            type: "stream_error",
            code: "upstream_stream_error",
          },
        })}\n\n`,
      );
    }
  } finally {
    if (!res.writableEnded) res.end();
  }
}

// -----------------------------------------------------------------------------
// HTTP Server
// -----------------------------------------------------------------------------
export function createServer() {
  return http.createServer(async (req, res) => {
    const url = new URL(req.url || "/", `http://${req.headers.host || "localhost"}`);

    if (req.method === "OPTIONS") {
      res.writeHead(204, {
        "Access-Control-Allow-Origin": "*",
        "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
        "Access-Control-Allow-Headers": "Content-Type, Authorization",
      });
      res.end();
      return;
    }

    const specInfo = loadLibrarySpec();
    const activeMode = resolveMode("auto");

    if (req.method === "GET" && url.pathname === "/health") {
      const componentCount = specInfo.spec?.components
        ? Object.keys(specInfo.spec.components).length
        : 0;
      const model =
        activeMode === "gateway"
          ? process.env.OPENUI_MODEL || "openai/gpt-5"
          : activeMode === "openai"
            ? process.env.OPENAI_MODEL || process.env.OPENUI_MODEL || "gpt-4o-mini"
            : "mock-offline";
      return sendJson(res, 200, {
        ok: true,
        mode: activeMode,
        model,
        gatewayAutofix: activeMode === "gateway" && isGatewayAutofixEnabled(),
        specLoaded: specInfo.loaded,
        specPath: specInfo.specPath,
        componentCount,
      });
    }

    if (req.method === "GET" && url.pathname === "/api/prompt") {
      const cloudParam = url.searchParams.get("cloud");
      const useCloud =
        cloudParam === "1" ||
        cloudParam === "true" ||
        (cloudParam === null && activeMode === "gateway" && isGatewayAutofixEnabled());
      const editMode = url.searchParams.get("editMode") === "1";
      try {
        const prompt = buildSystemPrompt(specInfo, { useCloud, editMode });
        return sendJson(res, 200, {
          mode: activeMode,
          cloud: useCloud,
          editMode,
          specLoaded: specInfo.loaded,
          specPath: specInfo.specPath,
          charCount: prompt.length,
          prompt,
        });
      } catch (err) {
        return sendJson(res, 500, {
          error: { message: err.message, type: "prompt_error", code: "prompt_generation_failed" },
        });
      }
    }

    if (req.method === "POST" && url.pathname === "/api/chat") {
      let body;
      try {
        body = await readJsonBody(req);
      } catch (err) {
        return sendJson(res, err.status || 400, {
          error: { message: err.message, type: "invalid_request_error", code: "bad_request" },
        });
      }

      const mode = resolveMode(body.mode);
      if (mode === "mock") {
        await handleMockStream(req, res, body);
        return;
      }
      await handleUpstreamStream(req, res, body, mode, specInfo);
      return;
    }

    sendJson(res, 404, {
      error: { message: `Not found: ${req.method} ${url.pathname}`, type: "not_found", code: "not_found" },
    });
  });
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  const server = createServer();
  const specInfo = loadLibrarySpec();
  const mode = resolveMode("auto");
  server.listen(PORT, HOST, () => {
    console.log(`[openui-godot server] Listening on http://${HOST}:${PORT}`);
    console.log(
      `[openui-godot server] Mode: ${mode}` +
        (mode === "gateway" && isGatewayAutofixEnabled() ? " (Gateway Autofix ON)" : ""),
    );
    console.log(
      `[openui-godot server] Library spec: ${specInfo.loaded ? specInfo.specPath : "not found (mock/default mode)"}`,
    );
  });
}
