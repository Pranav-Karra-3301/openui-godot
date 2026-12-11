#!/usr/bin/env node
/**
 * Verifies 100% backend interoperability between a Godot-exported `openui-spec.json`
 * (or fixture library.json) and `@openuidev/lang-core`:
 *   1. `generateSystemPrompt({ library: spec, ... })` includes all components, functions, actions, and tools.
 *   2. `generateSystemPrompt({ cloud: true, library: spec })` passes OpenUI Gateway structural validation.
 *   3. `createParser(spec.schema, spec.root)` and `createStreamingParser(...)` parse sample programs
 *      referencing the spec with zero errors.
 *
 * Usage:
 *   node tests/verify_prompt_parity.mjs [path/to/openui-spec.json]
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, "..");

// Resolve @openuidev/lang-core from examples/server/node_modules
const langCoreEntry = path.join(
  repoRoot,
  "examples",
  "server",
  "node_modules",
  "@openuidev",
  "lang-core",
  "dist",
  "index.mjs",
);

if (!fs.existsSync(langCoreEntry)) {
  console.error(
    `[FAIL] @openuidev/lang-core not found at ${langCoreEntry}. Run 'npm install' in examples/server first.`,
  );
  process.exit(1);
}

const { generateSystemPrompt, createParser, createStreamingParser } = await import(
  pathToFileURL(langCoreEntry).href
);

const argPath = process.argv[2];
const specPath = argPath
  ? path.resolve(process.cwd(), argPath)
  : path.join(repoRoot, "tests", "fixtures", "1.0", "library.json");

if (!fs.existsSync(specPath)) {
  console.error(`[FAIL] Spec file not found: ${specPath}`);
  process.exit(1);
}

let passed = 0;
let failed = 0;

function assertCheck(name, condition, detail = "") {
  if (condition) {
    passed++;
    console.log(`  [PASS] ${name}`);
  } else {
    failed++;
    console.error(`  [FAIL] ${name}${detail ? ` — ${detail}` : ""}`);
  }
}

// -----------------------------------------------------------------------------
// Schema-guided OpenUI Lang sample synthesizer
// -----------------------------------------------------------------------------
function synthesizeValue(propSchema, defs, depth = 0) {
  if (!propSchema || typeof propSchema !== "object") return "null";

  // Primitives and enums are always safe at any recursion depth
  if (Array.isArray(propSchema.enum) && propSchema.enum.length > 0) {
    return JSON.stringify(propSchema.enum[0]);
  }
  if (propSchema.const !== undefined) {
    return JSON.stringify(propSchema.const);
  }
  if (propSchema.type === "string") return '"hello"';
  if (propSchema.type === "number" || propSchema.type === "integer") return "42";
  if (propSchema.type === "boolean") return "true";

  if (depth > 6) {
    if (propSchema.type === "array") return "[]";
    if (propSchema.type === "object") return "{}";
    return "null";
  }

  if (typeof propSchema.$ref === "string") {
    const m = /^#\/\$defs\/(.+)$/.exec(propSchema.$ref);
    if (m && defs[m[1]]) {
      const targetName = m[1];
      const targetDef = defs[targetName];
      // Action refs
      if (targetName === "ActionExpression" || targetName === "OpenUrl") {
        return '@OpenUrl("https://example.com")';
      }
      if (targetDef?.properties?.type?.const) {
        const c = targetDef.properties.type.const;
        if (c === "open_url") return '@OpenUrl("https://example.com")';
        if (c === "continue_conversation") return '@ToAssistant("Next")';
        return `@${c}()`;
      }
      if (targetDef?.properties?.type?.type === "string" && targetDef?.properties?.params) {
        return '@ToAssistant("Run")';
      }
      return synthesizeComponentCall(targetName, defs, depth + 1);
    }
    return "null";
  }

  if (Array.isArray(propSchema.anyOf) && propSchema.anyOf.length > 0) {
    // Prefer a leaf/simple component (like Text, TextContent, Tag, Metric) to avoid deep recursion
    const preferred = propSchema.anyOf.find((opt) => {
      if (typeof opt?.$ref !== "string") return false;
      const m = /^#\/\$defs\/(.+)$/.exec(opt.$ref);
      if (!m || !defs[m[1]]) return false;
      const req = defs[m[1]].required || [];
      return req.every((r) => {
        const ps = defs[m[1]].properties?.[r];
        return ps && ["string", "number", "integer", "boolean"].includes(ps.type);
      });
    });
    return synthesizeValue(preferred || propSchema.anyOf[0], defs, depth + 1);
  }

  switch (propSchema.type) {
    case "array":
      if (depth >= 4) return "[]";
      if (propSchema.items) {
        return `[${synthesizeValue(propSchema.items, defs, depth + 1)}]`;
      }
      return "[]";
    case "object":
      return "{}";
    default:
      return '"ok"';
  }
}

function synthesizeComponentCall(compName, defs, depth = 0) {
  const def = defs[compName];
  if (!def || !def.properties) return `${compName}()`;
  const propEntries = Object.entries(def.properties);
  const required = new Set(def.required || []);

  // Emit positional args up to the last required prop
  let lastReqIdx = -1;
  propEntries.forEach(([key], idx) => {
    if (required.has(key)) lastReqIdx = idx;
  });

  const args = [];
  for (let i = 0; i <= lastReqIdx; i++) {
    const [key, schema] = propEntries[i];
    if (required.has(key)) {
      args.push(synthesizeValue(schema, defs, depth + 1));
    } else {
      args.push("null");
    }
  }
  return `${compName}(${args.join(", ")})`;
}

// -----------------------------------------------------------------------------
// Main Verification Suite
// -----------------------------------------------------------------------------
console.log(`\n=== OpenUI Prompt & Parser Parity Verification ===`);
console.log(`Spec: ${specPath}\n`);

const spec = JSON.parse(fs.readFileSync(specPath, "utf8"));

assertCheck("Spec parses as JSON object", spec && typeof spec === "object");
assertCheck(
  "Spec has components map",
  spec.components && typeof spec.components === "object" && Object.keys(spec.components).length > 0,
  `count=${Object.keys(spec.components || {}).length}`,
);
assertCheck(
  "Spec has schema.$defs",
  spec.schema && spec.schema.$defs && Object.keys(spec.schema.$defs).length > 0,
);

const rootName = spec.root || Object.keys(spec.components)[0];
const tools = Array.isArray(spec.tools) ? spec.tools : [];

// 1. Standard system prompt generation
console.log("\n1. Local System Prompt Generation:");
const systemPrompt = generateSystemPrompt({
  library: spec,
  promptOptions: {
    tools,
    toolCalls: tools.length > 0,
    bindings: true,
    builtinFunctions: true,
    editMode: true,
  },
});

assertCheck(
  "generateSystemPrompt() returns non-empty prompt",
  typeof systemPrompt === "string" && systemPrompt.length > 200,
  `length=${systemPrompt.length}`,
);
assertCheck("Prompt declares root component rule", systemPrompt.includes(`root = ${rootName}(`));

const missingComponents = Object.keys(spec.components).filter(
  (name) => !systemPrompt.includes(`${name}(`),
);
assertCheck(
  `All ${Object.keys(spec.components).length} components appear in system prompt`,
  missingComponents.length === 0,
  `missing: ${missingComponents.join(", ")}`,
);

const fnNames = Object.keys(spec.functions || {});
if (fnNames.length > 0) {
  const missingFns = fnNames.filter((name) => !systemPrompt.includes(`@${name}(`));
  assertCheck(
    `All ${fnNames.length} custom functions appear in system prompt`,
    missingFns.length === 0,
    `missing: ${missingFns.join(", ")}`,
  );
} else {
  assertCheck("Built-in functions section included", systemPrompt.includes("@Count("));
}

const actionNames = Object.keys(spec.actions || {});
if (actionNames.length > 0) {
  const missingActions = actionNames.filter((name) => !systemPrompt.includes(`@${name}(`));
  assertCheck(
    `All ${actionNames.length} custom actions appear in system prompt`,
    missingActions.length === 0,
    `missing: ${missingActions.join(", ")}`,
  );
}

if (tools.length > 0) {
  const missingTools = tools
    .map((t) => (typeof t === "string" ? t : t.name))
    .filter((name) => !systemPrompt.includes(name));
  assertCheck(
    `All ${tools.length} tools appear in system prompt`,
    missingTools.length === 0,
    `missing: ${missingTools.join(", ")}`,
  );
}

// 2. Cloud / Gateway config block generation (Autofix compatibility)
console.log("\n2. OpenUI Gateway (cloud: true) Validation:");
let cloudPrompt = "";
let cloudError = null;
try {
  cloudPrompt = generateSystemPrompt({ cloud: true, library: spec });
} catch (err) {
  cloudError = err;
}
assertCheck(
  "generateSystemPrompt({ cloud: true, library }) validates cleanly",
  cloudError === null && cloudPrompt.startsWith("]]>openui:config\n"),
  cloudError ? cloudError.message : "missing config header",
);

if (!cloudError) {
  const jsonPart = cloudPrompt.slice("]]>openui:config\n".length);
  const parsedCloud = JSON.parse(jsonPart);
  assertCheck(
    "Cloud config embeds chatLibrary.schema.$defs",
    parsedCloud?.chatLibrary?.schema?.$defs &&
      Object.keys(parsedCloud.chatLibrary.schema.$defs).length ===
        Object.keys(spec.schema.$defs).length,
  );
}

// 3. Parser & Streaming Parser parity
console.log("\n3. @openuidev/lang-core Parser & StreamParser Interoperability:");
const parser = createParser(spec.schema, rootName);
const defs = spec.schema.$defs;

const rootCall = synthesizeComponentCall(rootName, defs, 0);
const sampleProgramA = `root = ${rootCall}`;
const parsedA = parser.parse(sampleProgramA);
assertCheck(
  `Sample A parses cleanly (${sampleProgramA.slice(0, 72)}${sampleProgramA.length > 72 ? "..." : ""})`,
  parsedA.root !== null &&
    parsedA.root.typeName === rootName &&
    parsedA.meta.errors.length === 0,
  parsedA.meta.errors.map((e) => `${e.code}: ${e.message}`).join("; "),
);

// Sample B: Hoisted reference + $state variable + @Count builtin
const rootDef = defs[rootName];
const firstReqKey = (rootDef?.required || [])[0];
const firstReqSchema = firstReqKey ? rootDef.properties?.[firstReqKey] : null;
let sampleProgramB = `$count = @Count([1, 2, 3])\n${sampleProgramA}`;
if (firstReqSchema?.type === "array" && firstReqSchema.items) {
  const childExpr = synthesizeValue(firstReqSchema.items, defs, 1);
  const rootArgs = [];
  const propEntries = Object.entries(rootDef.properties || {});
  let lastReq = -1;
  propEntries.forEach(([k], i) => {
    if ((rootDef.required || []).includes(k)) lastReq = i;
  });
  for (let i = 0; i <= lastReq; i++) {
    const [k, s] = propEntries[i];
    if (k === firstReqKey) rootArgs.push("[child1]");
    else if ((rootDef.required || []).includes(k)) rootArgs.push(synthesizeValue(s, defs, 1));
    else rootArgs.push("null");
  }
  sampleProgramB = `$count = @Count([1, 2, 3])\nroot = ${rootName}(${rootArgs.join(", ")})\nchild1 = ${childExpr}`;
}

const parsedB = parser.parse(sampleProgramB);
const stateCountVal = parsedB.stateDeclarations?.["$count"] ?? parsedB.stateDeclarations?.count;
assertCheck(
  "Sample B (hoisted ref + $state + @Count) parses cleanly",
  parsedB.root !== null &&
    stateCountVal === 3 &&
    parsedB.meta.errors.length === 0,
  `state=${JSON.stringify(parsedB.stateDeclarations)} errors=${JSON.stringify(parsedB.meta.errors)}`,
);

// Streaming parser test on Sample B in 7-char chunks
const streamParser = createStreamingParser(spec.schema, rootName);
for (let i = 0; i < sampleProgramB.length; i += 7) {
  streamParser.push(sampleProgramB.slice(i, i + 7));
}
const streamedB = streamParser.getResult(true);
assertCheck(
  "createStreamingParser matches batch parse with zero errors",
  streamedB.root !== null &&
    streamedB.root.typeName === parsedB.root?.typeName &&
    streamedB.meta.incomplete === false &&
    streamedB.meta.errors.length === 0,
  `errors=${JSON.stringify(streamedB.meta.errors)}`,
);

// Summary
console.log(`\nResult: ${passed} passed, ${failed} failed.`);
process.exit(failed === 0 ? 0 : 1);
