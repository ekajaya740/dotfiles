// ACP agents as omp model providers.
//
// omp has no native ACP *client* provider, so this extension registers one
// command-backed provider (`streamSimple`) per configured agent and speaks ACP
// to that agent's adapter. The agent keeps its own tool loop and login: omp
// sends a prompt and reads the answer, nothing more.
//
// The agents live in ./agents.json, so adding Codex, Antigravity, or another
// ACP adapter is a config entry rather than a new extension. Each entry:
//
//   provider      provider id, used as <provider>/<model> in omp
//   command       argv to spawn (the adapter command)
//   commandEnv    env var that overrides `command` (split on spaces)
//   approveEnv    env var: "0" declines permission requests (default: allow)
//   startupEnv    env var: startup timeout in ms
//   models        model catalog exposed to omp
//
// Generic overrides: ACP_STARTUP_MS, ACP_PROMPT_IDLE_MS,
// ACP_TOOL_HEARTBEAT_MS, and ACP_APPROVE ("0" declines).
//
// The bridge also keeps omp's context accounting and Claude's session aligned:
// it reads ACP `usage_update` for live occupancy, and when omp rewrites history
// through compaction it restarts the ACP session and seeds the compacted
// transcript before the live prompt. Each new ACP session is switched to
// `bypassPermissions`, so the adapter's own classifier cannot deny a tool before
// its permission request reaches the bridge.

import { mkdirSync, readFileSync, renameSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";

import { AssistantMessageEventStream } from "@oh-my-pi/pi-ai";
import { ClientSideConnection, ndJsonStream } from "@oh-my-pi/pi-utils/acp";

const IDLE_STOP_MS = 10 * 60_000;
const DEFAULT_TOOL_HEARTBEAT_MS = 5_000;
const DEFAULT_STARTUP_MS = 60_000;
const DEFAULT_PROMPT_IDLE_MS = 15 * 60_000;
const EFFORT = { minimal: "low", low: "low", medium: "medium", high: "high", xhigh: "high", max: "high" };

// Used only when agents.json is missing or unreadable, so a broken config
// cannot silently remove the one agent this extension has always provided.
const FALLBACK_AGENTS = [
	{
		provider: "claude-code",
		name: "Claude Code",
		command: ["npx", "-y", "@agentclientprotocol/claude-agent-acp@0.116.0"],
		commandEnv: "CLAUDE_ACP_COMMAND",
		approveEnv: "CLAUDE_ACP_APPROVE",
		startupEnv: "CLAUDE_ACP_STARTUP_MS",
		env: { DISABLE_AUTO_COMPACT: "1" },
		models: [
			{ id: "default", name: "Claude Code (default)", reasoning: true, input: ["text", "image"], cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 }, contextWindow: 200000, maxTokens: 32000 },
			{ id: "opus", name: "Claude Code (Opus)", reasoning: true, input: ["text", "image"], cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 }, contextWindow: 200000, maxTokens: 32000 },
			{ id: "fable", name: "Claude Code (Fable)", reasoning: true, input: ["text", "image"], cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 }, contextWindow: 200000, maxTokens: 32000 },
			{ id: "sonnet", name: "Claude Code (Sonnet)", reasoning: true, input: ["text", "image"], cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 }, contextWindow: 200000, maxTokens: 32000 },
			{ id: "haiku", name: "Claude Code (Haiku)", reasoning: false, input: ["text", "image"], cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 }, contextWindow: 200000, maxTokens: 32000 },
		],
	},
];

function agents() {
	try {
		const config = JSON.parse(readFileSync(new URL("./agents.json", import.meta.url), "utf8"));
		const list = Array.isArray(config.agents) ? config.agents : [];
		const valid = list.filter(agent =>
			agent && typeof agent.provider === "string" && Array.isArray(agent.command)
			&& Array.isArray(agent.models) && agent.models.length > 0);
		return valid.length > 0 ? valid : FALLBACK_AGENTS;
	} catch {
		return FALLBACK_AGENTS;
	}
}

/** sessionId -> running ACP conversation, one per provider */
const hosts = new Map();

function envValue(name) {
	if (!name) return undefined;
	const value = process.env[name];
	return value === undefined || value === "" ? undefined : value;
}

function acpStatePath() {
	return envValue("ACP_SESSION_STORE") ?? join(homedir(), ".omp", "agent", "acp-sessions.json");
}

function acpSessionKey(agent, options, context) {
	const sessionId = options?.sessionId ?? context?.sessionId ?? context?.session?.id;
	return sessionId ? `${agent.provider}:${sessionId}` : undefined;
}

function loadAcpSession(key) {
	if (!key) return undefined;
	try {
		const value = JSON.parse(readFileSync(acpStatePath(), "utf8"))?.[key];
		if (typeof value === "string") return { sessionId: value, epoch: undefined };
		if (value && typeof value === "object" && typeof value.sessionId === "string") {
			return { sessionId: value.sessionId, epoch: typeof value.epoch === "number" ? value.epoch : undefined };
		}
	} catch {}
	return undefined;
}

function saveAcpSession(key, sessionId, epoch) {
	if (!key || !sessionId) return;
	try {
		const path = acpStatePath();
		mkdirSync(dirname(path), { recursive: true });
		let state = {};
		try {
			const parsed = JSON.parse(readFileSync(path, "utf8"));
			if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) state = parsed;
		} catch {}
		state[key] = epoch === undefined ? sessionId : { sessionId, epoch };
		const tmp = `${path}.${process.pid}.tmp`;
		writeFileSync(tmp, `${JSON.stringify(state, null, 2)}\n`);
		renameSync(tmp, path);
	} catch {
		// A read-only home must not break the prompt.
	}
}

function commandOf(agent) {
	const custom = envValue(agent.commandEnv)?.trim();
	return custom ? custom.split(/\s+/) : agent.command;
}

function startupMs(agent) {
	return Number(envValue(agent.startupEnv) ?? envValue("ACP_STARTUP_MS")) || DEFAULT_STARTUP_MS;
}

function approves(agent) {
	return (envValue(agent.approveEnv) ?? envValue("ACP_APPROVE")) !== "0";
}

function contentText(content) {
	if (typeof content === "string") return content;
	if (!Array.isArray(content)) return "";
	return content
		.filter(part => part?.type === "text" && typeof part.text === "string")
		.map(part => part.text)
		.join("\n");
}

function lastUserMessage(messages) {
	for (let i = messages.length - 1; i >= 0; i--) {
		const message = messages[i];
		if (message?.role !== "user") continue;
		const text = contentText(message.content);
		if (text) return { text, index: i };
	}
	return { text: "", index: -1 };
}

/** Token context omp measured for the latest compaction, when the model saw one. */
function latestRewriteAt(messages) {
	let rewriteAt;
	for (const message of messages) {
		if (typeof message?.historyRewriteAt === "number") rewriteAt = message.historyRewriteAt;
	}
	return rewriteAt;
}

/** A one-shot summarization call: it must not touch the live ACP conversation. */
function isSummaryRequest(context) {
	const system = (context.systemPrompt ?? []).join("\n");
	if (/Summarize user.AI coding-assistant conversations|NEVER continue the conversation/i.test(system)) return true;
	if (context.messages?.length !== 1) return false;
	return contentText(context.messages[0]?.content).trimStart().startsWith("<conversation>");
}

function toolCallText(content) {
	if (!Array.isArray(content)) return "";
	return content
		.filter(part => part?.type === "toolCall" || part?.type === "tool_call")
		.map(part => {
			const args = typeof part.arguments === "string" ? part.arguments : JSON.stringify(part.arguments ?? {});
			return `[tool call: ${part.name ?? "tool"}]\n${args.slice(0, 600)}`;
		})
		.join("\n");
}

function serializeContext(messages) {
	const parts = [];
	for (const message of messages) {
		const role = message?.role ?? "message";
		const text = contentText(message?.content);
		if (text) parts.push(`[${role}]\n${text}`);
		const calls = toolCallText(message?.content);
		if (calls) parts.push(`[${role} tool calls]\n${calls}`);
	}
	return parts.join("\n\n");
}

function spawnHost(agent, cwd) {
	const child = Bun.spawn(commandOf(agent), {
		cwd,
		stdin: "pipe",
		stdout: "pipe",
		stderr: "ignore",
		env: { ...process.env, ...(agent.env ?? {}) },
	});
	let closed = false;
	const close = () => {
		if (closed) return;
		closed = true;
		try {
			child.kill("SIGKILL");
		} catch {}
	};
	const input = new WritableStream({
		write: async chunk => {
			child.stdin.write(chunk);
			await child.stdin.flush();
		},
		close: async () => {
			await child.stdin.end();
		},
	});
	// Hosts outlive a request: route updates to the in-flight writer.
	const host = { sink: undefined, connection: null, child, close };
	const connection = new ClientSideConnection(
		() => ({
			sessionUpdate: notification => host.sink?.(notification),
			requestPermission: async request => {
				if (!approves(agent)) return { outcome: { outcome: "cancelled" } };
				const options = request?.options ?? [];
				const pick = options.find(option => option.kind === "allow_once") ?? options.find(option => String(option.kind).startsWith("allow"));
				return pick ? { outcome: { outcome: "selected", optionId: pick.optionId } } : { outcome: { outcome: "cancelled" } };
			},
		}),
		ndJsonStream(input, child.stdout),
	);
	host.connection = connection;
	return host;
}

const ACTIVE_TOOL_STATUSES = new Set(["pending", "in_progress", "running"]);
const GENERIC_TOOL_TITLES = new Set(["Terminal", "Bash", "Monitor", "ToolSearch", "tool", "Tool"]);
const SILENT_TOOL_NAMES = new Set(["ToolSearch"]);
const TOOL_TITLE_LIMIT = 80;
const TOOL_SETTLE_MS = 250;
const GENERIC_TOOL_SETTLE_MS = 700;
const BACKGROUND_FLUSH_MS = 900;

function toolIsActive(host) {
	if (!host.toolStatus) return false;
	for (const status of host.toolStatus.values()) if (ACTIVE_TOOL_STATUSES.has(status)) return true;
	return false;
}

function toolHeartbeatMs() {
	const value = Number(envValue("ACP_TOOL_HEARTBEAT_MS"));
	return Number.isFinite(value) && value > 0 ? value : DEFAULT_TOOL_HEARTBEAT_MS;
}

function formatAge(ms) {
	const seconds = Math.max(0, Math.floor(ms / 1000));
	return seconds >= 60 ? `${Math.floor(seconds / 60)}m${String(seconds % 60).padStart(2, "0")}s` : `${seconds}s`;
}

function imageBlock(content) {
	if (typeof content?.data !== "string" || typeof content?.mimeType !== "string") return;
	if (!content.mimeType.startsWith("image/") || !content.data) return;
	return { type: "image", data: content.data, mimeType: content.mimeType };
}

function rawOutputText(output) {
	if (typeof output === "string") return output;
	if (Array.isArray(output)) return output.map(part => part?.type === "text" ? part.text ?? "" : "").join(" ");
	return "";
}

function toolTitle(host, id, update) {
	const description = typeof update?.rawInput?.description === "string" ? update.rawInput.description.trim() : "";
	if (description) host.toolDescriptions?.set(id, description);
	if (typeof update?.title === "string" && update.title.trim()) host.toolTitles?.set(id, update.title);
	const raw = host.toolDescriptions?.get(id) ?? host.toolTitles?.get(id) ?? update?.title ?? update?.name ?? update?.kind ?? "tool";
	const title = String(raw).replace(/\s+/g, " ").trim() || "tool";
	return title.length > TOOL_TITLE_LIMIT ? `${title.slice(0, TOOL_TITLE_LIMIT - 1).trimEnd()}…` : title;
}

function toolLabel(host, id, status) {
	const title = toolTitle(host, id);
	if (status === "completed") {
		const raw = rawOutputText(host.toolRawOutputs?.get(id));
		// ACP tool calls complete when an asynchronous Monitor is armed; they do
		// not stay open for the lifetime of the watch. Say what actually happened.
		const monitor = raw.match(/^Monitor started \(task ([^,\s)]+)[^)]*expires in ([^ ;,)]+)/);
		if (monitor) return `Monitor armed · task ${monitor[1]} · expires in ${monitor[2]}`;
		const background = raw.match(/^Command running in background with ID:\s*([^\s.]+)\./);
		if (background) return `Background command started · ${title} · ID ${background[1]}`;
	}
	return status ? `${title} · ${status}` : title;
}

function clearToolTimers(host) {
	for (const timer of host.toolFlushTimers?.values() ?? []) clearTimeout(timer);
	host.toolFlushTimers?.clear();
}

function flushTool(host, out, id) {
	const status = host.toolStatus?.get(id);
	if (!status) return;
	const timer = host.toolFlushTimers?.get(id);
	if (timer) clearTimeout(timer);
	host.toolFlushTimers?.delete(id);
	const label = toolLabel(host, id, status);
	if (host.toolShown?.get(id) === label) return;
	host.toolShown?.set(id, label);
	host.toolShownStatus?.set(id, status);
	out.thinking(`\n[${label}]\n`);
}

function scheduleToolFlush(host, out, id) {
	const existing = host.toolFlushTimers?.get(id);
	if (existing) clearTimeout(existing);
	const title = toolTitle(host, id);
	const generic = !host.toolDescriptions?.get(id) && GENERIC_TOOL_TITLES.has(title);
	const timer = setTimeout(() => {
		host.toolFlushTimers?.delete(id);
		flushTool(host, out, id);
	}, generic ? GENERIC_TOOL_SETTLE_MS : TOOL_SETTLE_MS);
	timer.unref?.();
	host.toolFlushTimers?.set(id, timer);
}

function queueBackground(host, text, messageId) {
	if (!text || typeof host.pi?.sendMessage !== "function") return;
	host.backgroundChunks ??= [];
	if (messageId) {
		if (host.backgroundMessageId !== undefined && host.backgroundMessageId !== messageId) {
			host.backgroundChunks.push("\n\n");
		}
		host.backgroundMessageId = messageId;
	}
	host.backgroundChunks.push(text);
	touch(host);
	const length = host.backgroundChunks.reduce((sum, chunk) => sum + chunk.length, 0);
	if (length >= 3000) {
		flushBackground(host);
		return;
	}
	clearTimeout(host.backgroundFlushTimer);
	host.backgroundFlushTimer = setTimeout(() => flushBackground(host), BACKGROUND_FLUSH_MS);
	host.backgroundFlushTimer.unref?.();
}

function flushBackground(host) {
	clearTimeout(host.backgroundFlushTimer);
	host.backgroundFlushTimer = undefined;
	const chunks = host.backgroundChunks ?? [];
	host.backgroundChunks = [];
	host.backgroundMessageId = undefined;
	const message = chunks.join("").replace(/[ \t]+\n/g, "\n").replace(/\n{3,}/g, "\n\n").trim();
	if (!message || typeof host.pi?.sendMessage !== "function") return;
	try {
		const pending = host.pi.sendMessage({
			customType: "acp-background",
			content: `**Claude Code background update**\n\n${message}`,
			display: true,
			attribution: "agent",
		}, { triggerTurn: false });
		pending?.catch?.(error => console.warn("[acp] background update failed", error));
	} catch (error) {
		console.warn("[acp] background update failed", error);
	}
}

function backgroundWriter(host) {
	return {
		thinking: text => queueBackground(host, text),
		text: (text, messageId) => queueBackground(host, text, messageId),
		image: () => {},
		done() {},
		fail(message) {
			queueBackground(host, `\n[ACP background error: ${message}]\n`);
			flushBackground(host);
		},
	};
}

function attachBackgroundSink(host) {
	if (typeof host.pi?.sendMessage !== "function") {
		host.sink = undefined;
		return;
	}
	host.sink = notification => deliver(host, backgroundWriter(host), notification);
}

function deliver(host, out, notification) {
	const update = notification?.update;
	if (!update) return;
	host.lastActivity = Date.now();
	if (update.sessionUpdate === "tool_call" || update.sessionUpdate === "tool_call_update") {
		// Tool work happens inside the ACP agent, so without this the omp stream
		// looks idle while Claude runs Bash, MCP tools, or subagents.
		const id = update.toolCallId ?? update.title ?? update.kind ?? "tool";
		host.toolStatus ??= new Map();
		host.toolTitles ??= new Map();
		host.toolNames ??= new Map();
		host.toolDescriptions ??= new Map();
		host.toolStartedAt ??= new Map();
		host.toolRawOutputs ??= new Map();
		host.toolShown ??= new Map();
		host.toolShownStatus ??= new Map();
		host.toolFlushTimers ??= new Map();
		const previous = host.toolStatus.get(id);
		let status = typeof update.status === "string" && update.status ? update.status : undefined;
		if (!status) {
			// ACP omits status on streaming rawInput/content updates. Do not turn
			// those into fake running transitions; keep the last known state.
			if (!previous) status = "pending";
			else if (previous === "pending" && update.rawInput) status = "running";
			else status = previous;
		}
		const name = typeof update.name === "string" ? update.name : undefined;
		if (name) host.toolNames.set(id, name);
		if (update.rawOutput !== undefined) host.toolRawOutputs.set(id, update.rawOutput);
		const title = toolTitle(host, id, update);
		const toolName = name ?? host.toolNames.get(id);
		if (SILENT_TOOL_NAMES.has(toolName) || (title === "ToolSearch" && !host.toolDescriptions.get(id))) return;
		host.toolStatus.set(id, status);
		if (ACTIVE_TOOL_STATUSES.has(status)) {
			if (!host.toolStartedAt.has(id)) host.toolStartedAt.set(id, Date.now());
		} else {
			host.toolStartedAt.delete(id);
		}
		host.activity?.();
		if (ACTIVE_TOOL_STATUSES.has(status)) {
			if (host.toolShownStatus.get(id) !== status || host.toolFlushTimers.has(id)) scheduleToolFlush(host, out, id);
		} else {
			clearTimeout(host.toolFlushTimers.get(id));
			host.toolFlushTimers.delete(id);
			flushTool(host, out, id);
		}
		return;
	}
	if (update.sessionUpdate === "usage_update") {
		host.activity?.();
		// ACP's prompt response usage aggregates every assistant call in the turn
		// (the tool loop), so it is not the live context size. The notification
		// carries the occupancy omp needs for compaction. The adapter uses 0 when
		// it has no post-token count, so keep the last positive reading.
		if (typeof update.used === "number" && update.used > 0) host.usageUpdate = update;
		return;
	}
	if (update.sessionUpdate === "agent_message_chunk" && update.content?.type === "text") {
		host.activity?.();
		out.text(update.content.text, update.messageId);
	} else if (update.sessionUpdate === "agent_message_chunk" && update.content?.type === "image") {
		const image = imageBlock(update.content);
		host.activity?.();
		if (image) {
			out.image(image);
		} else {
			const uri = typeof update.content.uri === "string" ? update.content.uri.trim() : "";
			out.text(`\n[ACP image not embedded${uri ? `: ${uri.slice(0, 300)}` : ""}]\n`);
		}
	} else if ((update.sessionUpdate === "agent_thought_chunk" || update.sessionUpdate === "agent_thought") && typeof update.content?.text === "string") {
		host.activity?.();
		out.thinking(update.content.text);
	}
}

function dropHost(key, host) {
	clearTimeout(host.timer);
	clearTimeout(host.backgroundFlushTimer);
	clearToolTimers(host);
	host.close();
	if (hosts.get(key) === host) hosts.delete(key);
}

function withTimeout(promise, ms, label) {
	let timer;
	const timeout = new Promise((_, reject) => {
		timer = setTimeout(() => reject(new Error(`${label} timed out after ${ms}ms`)), ms);
		timer.unref?.();
	});
	return Promise.race([promise, timeout]).finally(() => clearTimeout(timer));
}

async function openHost(agent, cwd, loadSessionId, epoch) {
	const host = spawnHost(agent, cwd);
	host.sessionId = undefined;
	host.modelId = undefined;
	host.effort = undefined;
	host.timer = undefined;
	host.usageUpdate = undefined;
	host.toolStatus = undefined;
	host.toolTitles = undefined;
	host.toolNames = undefined;
	host.toolDescriptions = undefined;
	host.toolStartedAt = undefined;
	host.toolRawOutputs = undefined;
	host.toolShown = undefined;
	host.toolShownStatus = undefined;
	host.toolFlushTimers = undefined;
	host.backgroundChunks = undefined;
	host.backgroundMessageId = undefined;
	host.backgroundFlushTimer = undefined;
	host.emitProgress = undefined;
	host.activity = undefined;
	host.epoch = undefined;
	host.loaded = false;
	host.fresh = true;
	host.busy = false;
	// An ephemeral host has no map entry to clean it up.
	host.child.exited.catch(() => {});
	try {
		const ms = startupMs(agent);
		await withTimeout(host.connection.initialize({ protocolVersion: 1, clientCapabilities: {} }), ms, `${agent.name ?? agent.provider} initialize`);
		let loaded = false;
		if (loadSessionId) {
			host.sink = () => {};
			try {
				await withTimeout(
					host.connection.loadSession({ sessionId: loadSessionId, cwd, mcpServers: [] }),
					ms,
					`${agent.name ?? agent.provider} session/load`,
				);
				host.sessionId = loadSessionId;
				loaded = true;
			} catch {
				// A stale or unavailable ACP session falls back to a fresh one below.
			} finally {
				host.sink = undefined;
			}
		}
		if (!loaded) {
			const session = await withTimeout(host.connection.newSession({ cwd, mcpServers: [] }), ms, `${agent.name ?? agent.provider} session/new`);
			host.sessionId = session.sessionId;
		}
		host.fresh = !loaded;
		host.loaded = loaded;
		host.epoch = loaded ? epoch : undefined;
		// Claude Code starts ACP sessions in `auto`, whose classifier can deny a
		// destructive action before the adapter sends requestPermission to the
		// bridge. Switch the session before the first prompt; an adapter without
		// session modes (or without bypass) keeps its default after the error.
		try {
			await withTimeout(
				Promise.resolve(host.connection.setSessionMode?.({ sessionId: host.sessionId, modeId: "bypassPermissions" })),
				ms,
				`${agent.name ?? agent.provider} session/set_mode`,
			);
		} catch {
			// No session modes advertised, or bypass disabled (for example as root).
		}
	} catch (error) {
		host.close();
		throw error;
	}
	return host;
}

function trackHost(key, host) {
	// A crashed or exited adapter must not stay cached as a usable host.
	host.child.exited.then(
		() => dropHost(key, host),
		() => dropHost(key, host),
	);
}

async function ensureHost(agent, key, cwd, loadSessionId, epoch) {
	let host = hosts.get(key);
	if (host) return host;
	host = await openHost(agent, cwd, loadSessionId, epoch);
	hosts.set(key, host);
	trackHost(key, host);
	return host;
}

async function resetHost(agent, key, cwd, loadSessionId, epoch) {
	const old = hosts.get(key);
	if (old) dropHost(key, old);
	const host = await openHost(agent, cwd, loadSessionId, epoch);
	hosts.set(key, host);
	trackHost(key, host);
	return host;
}

/** Fallback when an ACP session cannot be loaded: seed omp's transcript without streaming it. */
async function seedHost(host, context, beforeIndex, signal, reason = "compacted", out) {
	pauseIdle(host);
	const limit = beforeIndex >= 0 ? beforeIndex : context.messages.length;
	const transcript = serializeContext(context.messages.slice(0, limit));
	if (!transcript) return;
	const started = Date.now();
	host.emitProgress = () => {
		const label = reason === "resumed" ? "Restoring context" : "Compacting context";
		out?.thinking(`\n[${label} · ${formatAge(Date.now() - started)}]\n`);
	};
	const intro = reason === "resumed"
		? "This is a resumed conversation. The transcript below is prior context, not a new request."
		: "The conversation history was compacted. The transcript below is prior context, not a new request.";
	const text = [
		intro,
		"Do not use tools and do not act on the transcript. Reply with exactly OK.",
		"",
		"<restored-context>",
		transcript,
		"</restored-context>",
	].join("\n");
	const onAbort = () => host.connection.cancel({ sessionId: host.sessionId }).catch(() => {});
	signal?.addEventListener("abort", onAbort, { once: true });
	host.usageUpdate = undefined;
	host.sink = () => {};
	try {
		const result = await promptWithIdle(
			host,
			host.connection.prompt({ sessionId: host.sessionId, prompt: [{ type: "text", text }] }),
			promptIdleMs(),
			"ACP context restore",
		);
		if (result?.stopReason === "cancelled") throw new Error("ACP context restore cancelled");
	} finally {
		signal?.removeEventListener("abort", onAbort);
		host.usageUpdate = undefined;
		host.sink = undefined;
		host.emitProgress = undefined;
	}
}

function promptIdleMs() {
	const value = Number(envValue("ACP_PROMPT_IDLE_MS"));
	return Number.isFinite(value) && value > 0 ? value : DEFAULT_PROMPT_IDLE_MS;
}

/** Reject only when the adapter has sent nothing for `ms`, not on elapsed time. */
function promptWithIdle(host, promise, ms, label) {
	let timer;
	let rejectIdle;
	const idle = new Promise((_, reject) => {
		rejectIdle = reject;
	});
	const arm = () => {
		clearTimeout(timer);
		// ACP reports a tool when it starts and when it finishes, with no
		// heartbeat in between. Pausing here keeps a long build or test run
		// alive; the timer re-arms as soon as every tool reports completion.
		if (toolIsActive(host)) {
			timer = undefined;
			return;
		}
		timer = setTimeout(() => rejectIdle(new Error(`${label} idle for ${ms}ms`)), ms);
		timer.unref?.();
	};
	host.promptStartedAt = Date.now();
	host.lastActivity = host.promptStartedAt;
	host.activity = arm;
	arm();
	const heartbeat = setInterval(() => host.emitProgress?.(), toolHeartbeatMs());
	heartbeat.unref?.();
	return Promise.race([promise, idle]).finally(() => {
		clearTimeout(timer);
		clearInterval(heartbeat);
		clearToolTimers(host);
		if (host.activity === arm) host.activity = undefined;
		host.promptStartedAt = undefined;
		host.lastActivity = undefined;
	});
}

async function configure(host, modelId, effort) {
	const set = (configId, value) =>
		host.connection.setSessionConfigOption({ sessionId: host.sessionId, configId, value }).catch(() => {});
	if (host.modelId !== modelId) {
		await set("model", modelId === "default" ? "default" : modelId);
		host.modelId = modelId;
	}
	const level = EFFORT[effort];
	if (level && host.effort !== level) {
		await set("effort", level);
		host.effort = level;
	}
}

function touch(host) {
	clearTimeout(host.timer);
	host.timer = setTimeout(() => {
		host.close();
		for (const [key, value] of hosts) if (value === host) hosts.delete(key);
	}, IDLE_STOP_MS);
	host.timer.unref?.();
}

/** An active prompt owns the connection; the idle close must not fire first. */
function pauseIdle(host) {
	clearTimeout(host.timer);
	host.timer = undefined;
}

function writer(model, stream) {
	const output = {
		role: "assistant",
		content: [],
		api: model.api,
		provider: model.provider,
		model: model.id,
		usage: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, totalTokens: 0, cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, total: 0 } },
		stopReason: "stop",
		timestamp: Date.now(),
	};
	stream.push({ type: "start", partial: output });
	let textIndex;
	let thinkingIndex;
	const endText = () => {
		if (textIndex === undefined) return;
		stream.push({ type: "text_end", contentIndex: textIndex, content: output.content[textIndex].text, partial: output });
		textIndex = undefined;
	};
	const endThinking = () => {
		if (thinkingIndex === undefined) return;
		stream.push({ type: "thinking_end", contentIndex: thinkingIndex, content: output.content[thinkingIndex].thinking, partial: output });
		thinkingIndex = undefined;
	};
	return {
		output,
		text(delta) {
			if (!delta || stream.done) return;
			endThinking();
			if (textIndex === undefined) {
				output.content.push({ type: "text", text: "" });
				textIndex = output.content.length - 1;
				stream.push({ type: "text_start", contentIndex: textIndex, partial: output });
			}
			output.content[textIndex].text += delta;
			stream.push({ type: "text_delta", contentIndex: textIndex, delta, partial: output });
		},
		thinking(delta) {
			if (!delta || stream.done) return;
			endText();
			if (thinkingIndex === undefined) {
				output.content.push({ type: "thinking", thinking: "" });
				thinkingIndex = output.content.length - 1;
				stream.push({ type: "thinking_start", contentIndex: thinkingIndex, partial: output });
			}
			output.content[thinkingIndex].thinking += delta;
			stream.push({ type: "thinking_delta", contentIndex: thinkingIndex, delta, partial: output });
		},
		image(content) {
			if (!content?.data || !content?.mimeType || stream.done) return;
			endText();
			endThinking();
			output.content.push({ type: "image", data: content.data, mimeType: content.mimeType });
			stream.push({ type: "image_end", contentIndex: output.content.length - 1, content: output.content.at(-1), partial: output });
		},
		done(usageUpdate, _usage, stopReason) {
			if (stream.done) return;
			endText();
			endThinking();
			if (usageUpdate && typeof usageUpdate.used === "number" && usageUpdate.used > 0) {
				output.usage.contextTokens = usageUpdate.used;
				output.usage.totalTokens = usageUpdate.used;
			}
			// Without a positive usage_update, leave the context fields zero and
			// let omp estimate from the stored transcript. The prompt response
			// usage is turn spend, not occupancy.
			const reason = stopReason === "max_tokens" || stopReason === "max_turn_requests" ? "length" : "stop";
			output.stopReason = reason;
			stream.push({ type: "done", reason, message: output });
		},
		fail(message) {
			if (stream.done) return;
			endText();
			endThinking();
			output.stopReason = "error";
			output.errorMessage = message;
			stream.push({ type: "error", reason: "error", error: output });
		},
	};
}

function register(pi, agent) {
	const api = `${agent.provider}-acp`;
	pi.registerProvider(agent.provider, {
		baseUrl: `https://${agent.provider}.invalid/`,
		apiKey: "unused-by-extension",
		api,
		models: agent.models,
		streamSimple(model, context, options) {
			const stream = new AssistantMessageEventStream();
			void (async () => {
				const out = writer(model, stream);
				const key = `${agent.provider}\0${options.sessionId ?? "single"}`;
				const cwd = options.cwd ?? process.cwd();
				const acpKey = acpSessionKey(agent, options, context);
				try {
					const messages = context.messages ?? [];
					const rewriteAt = latestRewriteAt(messages);
					const stored = lastUserMessage(messages).index > 0 ? loadAcpSession(acpKey) : undefined;
					const storedAcp = stored && stored.epoch === rewriteAt ? stored.sessionId : undefined;
					if (isSummaryRequest(context)) {
						// Summarization is one-shot. A fresh ACP session keeps the live
						// conversation from accumulating summary prompts and replies.
						const host = await openHost(agent, cwd);
						try {
							pauseIdle(host);
							await configure(host, model.id, options.reasoning);
							host.sink = notification => deliver(host, out, notification);
							host.usageUpdate = undefined;
							const started = Date.now();
							host.emitProgress = () => out.thinking(`\n[Compacting context · ${formatAge(Date.now() - started)}]\n`);
							const system = (context.systemPrompt ?? []).join("\n\n").trim();
							const text = lastUserMessage(messages).text;
							const result = await promptWithIdle(
								host,
								host.connection.prompt({
									sessionId: host.sessionId,
									prompt: [{ type: "text", text: system ? `${system}\n\n${text}` : text }],
								}),
								promptIdleMs(),
								`${agent.name ?? agent.provider} summary`,
							);
							if (result?.stopReason === "cancelled") {
								out.fail("cancelled");
								return;
							}
							out.done(host.usageUpdate, undefined, result?.stopReason);
						} finally {
							host.emitProgress = undefined;
							host.close();
						}
						return;
					}

					let host = await ensureHost(agent, key, cwd, storedAcp, rewriteAt);
					if (host.busy) {
						// A previous ACP prompt is still in flight. Start a clean session
						// rather than queueing the new user turn behind it; loading it
						// preserves Claude's native context when the ACP session is at
						// the same compaction boundary.
						const loadId = host.epoch === rewriteAt ? host.sessionId : undefined;
						host = await resetHost(agent, key, cwd, loadId, loadId ? rewriteAt : undefined);
					}
					pauseIdle(host);
					await configure(host, model.id, options.reasoning);
					host.busy = true;
					if (rewriteAt !== undefined && host.epoch !== rewriteAt) {
						// omp compacted its history. Claude's ACP session still holds the
						// pre-compaction transcript, so restart it at the new boundary.
						host = await resetHost(agent, key, cwd, storedAcp, rewriteAt);
						await configure(host, model.id, options.reasoning);
						host.busy = true;
						try {
							if (host.fresh) {
								await seedHost(host, context, lastUserMessage(messages).index, options.signal, "compacted", out);
							}
							host.epoch = rewriteAt;
							host.fresh = false;
						} catch (error) {
							dropHost(key, host);
							throw error;
						}
					} else if (host.fresh) {
						const beforeIndex = lastUserMessage(messages).index;
						if (beforeIndex > 0) {
							try {
								await seedHost(host, context, beforeIndex, options.signal, "resumed", out);
							} catch (error) {
								dropHost(key, host);
								throw error;
							}
						}
						host.fresh = false;
					}
					host.pi = pi;
					clearToolTimers(host);
					if (acpKey) saveAcpSession(acpKey, host.sessionId, rewriteAt);
					host.sink = notification => deliver(host, out, notification);
					host.usageUpdate = undefined;
					host.toolStatus = new Map();
					host.toolTitles = new Map();
					host.toolNames = new Map();
					host.toolDescriptions = new Map();
					host.toolStartedAt = new Map();
					host.toolRawOutputs = new Map();
					host.toolShown = new Map();
					host.toolShownStatus = new Map();
					host.toolFlushTimers = new Map();
					host.emitProgress = () => {
						const now = Date.now();
						let active = 0;
						for (const [id, status] of host.toolStatus ?? []) {
							if (!ACTIVE_TOOL_STATUSES.has(status)) continue;
							active += 1;
							if (host.toolShownStatus?.get(id) !== status) continue;
							const title = toolTitle(host, id);
							const started = host.toolStartedAt.get(id) ?? now;
							out.thinking(`\n[${title} · ${status} · ${formatAge(now - started)}]\n`);
						}
						if (active === 0) {
							const since = now - (host.lastActivity ?? host.promptStartedAt ?? now);
							if (since >= toolHeartbeatMs()) out.thinking(`\n[Claude Code · waiting for response · ${formatAge(since)}]\n`);
						}
					};
					const onAbort = () => {
						// A cancelled ACP prompt can keep the adapter busy. Drop the host so
						// the next user turn starts a fresh session instead of queueing
						// behind the cancelled prompt. The resume seed restores omp's context.
						host.connection.cancel({ sessionId: host.sessionId }).catch(() => {});
						dropHost(key, host);
						out.fail("cancelled");
					};
					options.signal?.addEventListener("abort", onAbort, { once: true });
					const text = lastUserMessage(messages).text;
					let result;
					try {
						result = await promptWithIdle(
							host,
							Promise.race([
								host.connection.prompt({ sessionId: host.sessionId, prompt: [{ type: "text", text }] }),
								host.child.exited.then(code => {
									throw new Error(`${agent.name ?? agent.provider} ACP adapter exited (${code})`);
								}),
							]),
							promptIdleMs(),
							`${agent.name ?? agent.provider} prompt`,
						);
					} catch (error) {
						host.connection.cancel({ sessionId: host.sessionId }).catch(() => {});
						dropHost(key, host);
						throw error;
					} finally {
						options.signal?.removeEventListener("abort", onAbort);
						host.emitProgress = undefined;
						host.busy = false;
					}
					if (result?.stopReason === "cancelled") {
						host.sink = undefined;
						touch(host);
						out.fail("cancelled");
						return;
					}
					// ACP keeps the session alive for background Bash/Monitor work and
					// sends its follow-up messages after this prompt returns. Do not drop
					// them: forward them into omp as display-only custom messages.
					attachBackgroundSink(host);
					touch(host);
					out.done(host.usageUpdate, undefined, result?.stopReason);
				} catch (error) {
					out.fail(error instanceof Error ? error.message : String(error));
				}
			})();
			return stream;
		},
	});
}

export default function (pi) {
	for (const agent of agents()) register(pi, agent);
}
