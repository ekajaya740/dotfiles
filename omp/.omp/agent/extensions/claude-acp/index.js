// Claude Code as an omp model provider, over ACP.
//
// omp has no native ACP *client* provider, so this extension registers a
// command-backed provider (`streamSimple`) that speaks ACP to
// `@agentclientprotocol/claude-agent-acp` and turns its updates into omp
// assistant events. Claude Code keeps its own tool loop and login: omp sends a
// prompt and reads the answer, nothing more.
//
// Env:
//   CLAUDE_ACP_COMMAND     command line to run instead of npx (split on spaces)
//   CLAUDE_ACP_APPROVE=0   decline Claude's tool-permission requests instead of
//                          approving them (default: approve once)
//   CLAUDE_CODE_EXECUTABLE passed through to the adapter when set

import { AssistantMessageEventStream } from "@oh-my-pi/pi-ai";
import { ClientSideConnection, ndJsonStream } from "@oh-my-pi/pi-utils/acp";

const API = "claude-code-acp";
const DEFAULT_COMMAND = ["npx", "-y", "@agentclientprotocol/claude-agent-acp@0.116.0"];
const IDLE_STOP_MS = 10 * 60_000;

/** sessionId -> running ACP conversation */
const hosts = new Map();

function command() {
	const custom = process.env.CLAUDE_ACP_COMMAND?.trim();
	return custom ? custom.split(/\s+/) : DEFAULT_COMMAND;
}

function lastUserText(messages) {
	for (let i = messages.length - 1; i >= 0; i--) {
		const message = messages[i];
		if (message?.role !== "user") continue;
		const parts = Array.isArray(message.content) ? message.content : [{ type: "text", text: String(message.content ?? "") }];
		const text = parts
			.filter(part => part?.type === "text" && typeof part.text === "string")
			.map(part => part.text)
			.join("\n");
		if (text) return text;
	}
	return "";
}

function spawnHost(cwd, onUpdate) {
	const child = Bun.spawn(command(), {
		cwd,
		stdin: "pipe",
		stdout: "pipe",
		stderr: "ignore",
		env: process.env,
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
	const connection = new ClientSideConnection(
		() => ({
			sessionUpdate: onUpdate,
			requestPermission: async request => {
				if (process.env.CLAUDE_ACP_APPROVE === "0") return { outcome: { outcome: "cancelled" } };
				const options = request?.options ?? [];
				const pick = options.find(option => option.kind === "allow_once") ?? options.find(option => String(option.kind).startsWith("allow"));
				return pick ? { outcome: { outcome: "selected", optionId: pick.optionId } } : { outcome: { outcome: "cancelled" } };
			},
		}),
		ndJsonStream(input, child.stdout),
	);
	return { connection, child, close };
}

const STARTUP_MS = Number(process.env.CLAUDE_ACP_STARTUP_MS) || 60_000;

function dropHost(key, host) {
	clearTimeout(host.timer);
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

async function ensureHost(key, cwd, onUpdate) {
	let host = hosts.get(key);
	if (host) {
		return host;
	}
	host = spawnHost(cwd, notification => onUpdate(host, notification));
	host.sessionId = undefined;
	host.modelId = undefined;
	host.effort = undefined;
	host.timer = undefined;
	hosts.set(key, host);
	// A crashed or exited adapter must not stay cached as a usable host.
	host.child.exited.then(
		() => dropHost(key, host),
		() => dropHost(key, host),
	);
	try {
		await withTimeout(host.connection.initialize({ protocolVersion: 1, clientCapabilities: {} }), STARTUP_MS, "Claude ACP initialize");
		const session = await withTimeout(host.connection.newSession({ cwd, mcpServers: [] }), STARTUP_MS, "Claude ACP session/new");
		host.sessionId = session.sessionId;
	} catch (error) {
		dropHost(key, host);
		throw error;
	}
	return host;
}

const EFFORT = { minimal: "low", low: "low", medium: "medium", high: "high", xhigh: "high", max: "high" };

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
		done(usage) {
			if (stream.done) return;
			endText();
			endThinking();
			if (usage) {
				output.usage.input = usage.inputTokens ?? 0;
				output.usage.output = usage.outputTokens ?? 0;
				output.usage.cacheRead = usage.cachedReadTokens ?? 0;
				output.usage.cacheWrite = usage.cachedWriteTokens ?? 0;
				output.usage.totalTokens = output.usage.input + output.usage.output + output.usage.cacheRead + output.usage.cacheWrite;
			}
			stream.push({ type: "done", reason: "stop", message: output });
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

export default function (pi) {
	pi.registerProvider("claude-code", {
		baseUrl: "https://claude-code.invalid/",
		apiKey: "unused-by-extension",
		api: API,
		models: [
			{ id: "default", name: "Claude Code (default)", reasoning: true, input: ["text", "image"], cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 }, contextWindow: 200000, maxTokens: 32000 },
			{ id: "opus", name: "Claude Code (Opus)", reasoning: true, input: ["text", "image"], cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 }, contextWindow: 200000, maxTokens: 32000 },
			{ id: "fable", name: "Claude Code (Fable)", reasoning: true, input: ["text", "image"], cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 }, contextWindow: 200000, maxTokens: 32000 },
			{ id: "sonnet", name: "Claude Code (Sonnet)", reasoning: true, input: ["text", "image"], cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 }, contextWindow: 200000, maxTokens: 32000 },
			{ id: "haiku", name: "Claude Code (Haiku)", reasoning: false, input: ["text", "image"], cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 }, contextWindow: 200000, maxTokens: 32000 },
		],
		streamSimple(model, context, options) {
			const stream = new AssistantMessageEventStream();
			void (async () => {
				const out = writer(model, stream);
				const key = options.sessionId ?? "single";
				const cwd = options.cwd ?? process.cwd();
				try {
					const host = await ensureHost(key, cwd, (h, notification) => {
						const update = notification?.update;
						if (!update) return;
						if (update.sessionUpdate === "agent_message_chunk" && update.content?.type === "text") out.text(update.content.text);
						else if ((update.sessionUpdate === "agent_thought_chunk" || update.sessionUpdate === "agent_thought") && typeof update.content?.text === "string") out.thinking(update.content.text);
					});
					touch(host);
					await configure(host, model.id, options.reasoning);
					const onAbort = () => {
						host.connection.cancel({ sessionId: host.sessionId }).catch(() => {});
						out.fail("cancelled");
					};
					options.signal?.addEventListener("abort", onAbort, { once: true });
					const text = lastUserText(context.messages ?? []);
					const result = await Promise.race([
						host.connection.prompt({ sessionId: host.sessionId, prompt: [{ type: "text", text }] }),
						host.child.exited.then(code => {
							throw new Error(`Claude ACP adapter exited (${code})`);
						}),
					]);
					options.signal?.removeEventListener("abort", onAbort);
					touch(host);
					out.done(result?.usage);
				} catch (error) {
					out.fail(error instanceof Error ? error.message : String(error));
				}
			})();
			return stream;
		},
	});
}
