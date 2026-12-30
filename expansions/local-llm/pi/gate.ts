/**
 * Gate for a local agent in Pi: asks before every command and edit, keeps the agent in its folder,
 * never opens key files, and sends text only to a model on this computer.
 *
 * Pi's settings switch all tools off ("defaultTools": []); this file switches them on. Not loaded means no tools.
 * It limits what a confused model does by accident. It is not a sandbox: an approved command can do anything you can.
 */
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { existsSync, readFileSync, realpathSync } from "node:fs";
import { basename, dirname, isAbsolute, join, relative, resolve } from "node:path";

const SECRET_NAME =
	/^(\.env.*|.*\.env|\.netrc|_netrc|\.npmrc|\.pypirc|\.git-credentials|auth\.json|\.?credentials(\..*)?|secrets?(\..*)?|id_(rsa|dsa|ecdsa|ed25519).*|.*\.(pem|key|pfx|p12|ppk|kdbx|jks|keystore))$/i;
const SECRET_FOLDER = /^(\.ssh|\.aws|\.gnupg|\.azure|\.kube)$/i;
const TOOLS = ["read", "ls", "edit", "write", "bash"];
const LONGEST_COMMAND = 2000;
const LOCAL_HOSTS = ["localhost", "127.0.0.1", "[::1]"];

export function isLocalUrl(url: string | undefined): boolean {
	try {
		return LOCAL_HOSTS.includes(new URL(url ?? "").hostname);
	} catch {
		return false;
	}
}

/** The real place of a path: links followed, also when the last parts do not exist yet. */
export function realPlace(path: string, cwd: string): string {
	let existing = resolve(cwd, path);
	const missing: string[] = [];
	while (!existsSync(existing)) {
		const parent = dirname(existing);
		if (parent === existing) break;
		missing.unshift(basename(existing));
		existing = parent;
	}
	return join(existsSync(existing) ? realpathSync.native(existing) : existing, ...missing);
}

export function isInside(place: string, folder: string): boolean {
	const rest = relative(folder, place);
	return rest === "" || (!isAbsolute(rest) && rest !== ".." && !/^\.\.[\\/]/.test(rest));
}

export function isSecretPath(place: string): boolean {
	// "notes.txt:stream", "key.pem." and "key.pem " all open the same file on Windows.
	const parts = place.split(/[\\/]/).map((part, index) => (index === 0 ? part : part.replace(/:.*$/, "").replace(/[. ]+$/, "")));
	return parts.some((part) => SECRET_NAME.test(part) || SECRET_FOLDER.test(part));
}

/** A command is only text, so this finds plain mentions; the person who approves it is the real check. */
export function mentionsSecret(command: string): boolean {
	return command.split(/[\s'"`=<>|;&(),:@$]+/).some((word) => isSecretPath(`x/${word}`));
}

function modelIsLocal(ctx: ExtensionContext): boolean {
	return ctx.model !== undefined && isLocalUrl(ctx.model.baseUrl) && !/[:-]cloud$/i.test(ctx.model.id);
}

/** Ollama passes some models on to its cloud through the same local address, unless its cloud is switched off. */
async function whyNotLocal(ctx: ExtensionContext): Promise<string | undefined> {
	if (!modelIsLocal(ctx)) return "this model is not on this computer. Choose a local one with /model";
	const get = (path: string) =>
		fetch(new URL(path, ctx.model?.baseUrl), { redirect: "error", signal: AbortSignal.timeout(5000) });
	try {
		if (!(await get("/api/version")).ok) return undefined; // not Ollama: no such cloud
		const status = (await (await get("/api/status")).json()) as { cloud?: { disabled?: unknown } };
		return status.cloud?.disabled === true ? undefined : "Ollama's cloud is on. Set OLLAMA_NO_CLOUD=1 and restart Ollama";
	} catch {
		return "the local model server does not answer, or does not say that its cloud is off";
	}
}

function lines(text: string): number {
	return text === "" ? 0 : text.replace(/\n$/, "").split("\n").length;
}

/** Control characters could hide a part of the text in the terminal. */
function visible(text: string): string {
	return text.replace(/[\u0000-\u0008\u000b-\u001f\u007f-\u009f\u200b-\u200f\u2028-\u202e\u2060-\u2069\ufeff]/g, (c) => `\\u${c.charCodeAt(0).toString(16).padStart(4, "0")}`);
}

/** What is cut off is said, so nobody approves text they did not see without knowing it. */
function shorten(text: string, limit = 3000): string {
	return text.length <= limit ? text : `NOT ALL SHOWN: ${text.length - limit} more characters\n${text.slice(0, limit)}`;
}

async function ask(ctx: ExtensionContext, title: string, details: string) {
	if (!ctx.hasUI) return { block: true, reason: `${title}: nobody can be asked in this mode, so it was not done` };
	const yes = await ctx.ui.confirm(title, visible(details));
	return yes ? undefined : { block: true, reason: "The user said no. Do not try the same thing another way: ask what to do." };
}

export default function (pi: ExtensionAPI) {
	pi.on("session_start", () => pi.setActiveTools(TOOLS));

	pi.on("input", async (_event, ctx) => {
		const why = await whyNotLocal(ctx);
		if (!why) return { action: "continue" };
		ctx.ui.notify(`Not sent: ${why}.`, "error");
		return { action: "handled" };
	});

	// Summaries of a long talk are requests of their own and pass none of the other checks.
	const stopSummary = async (_event: unknown, ctx: ExtensionContext) => {
		const why = await whyNotLocal(ctx);
		if (!why) return undefined;
		ctx.ui.notify(`Not summarised: ${why}.`, "error");
		return { cancel: true };
	};
	pi.on("session_before_compact", stopSummary);
	pi.on("session_before_tree", stopSummary);

	// Every request of a run, also when the model or the server changed on the way: an empty one goes out instead.
	pi.on("before_provider_request", async (_event, ctx) => {
		if (!(await whyNotLocal(ctx))) return undefined;
		ctx.abort();
		return {};
	});

	pi.on("tool_call", async (event, ctx) => {
		if (!modelIsLocal(ctx)) return { block: true, reason: "The model is not on this computer", terminate: true };
		const input = event.input as { path?: unknown; command?: unknown };

		if (event.toolName === "bash" || event.toolName === "powershell") {
			const command = String(input.command ?? "");
			if (mentionsSecret(command)) return { block: true, reason: "Commands that touch keys or .env files are not allowed" };
			if (command.length > LONGEST_COMMAND) return { block: true, reason: "The command is too long to check. Use a shorter one" };
			const wide = /\*|(?<!\$)\?/.test(command) ? "It has a wildcard: that can take in more files than you expect.\n\n" : "";
			return ask(ctx, "Run this command?", wide + command);
		}

		if (["read", "ls", "find", "grep", "edit", "write"].includes(event.toolName)) {
			const wanted = String(input.path ?? ".");
			if (/^(file:|~|@|[\\/]{2})/i.test(wanted)) return { block: true, reason: "Give a plain path inside the working folder" };
			const place = realPlace(wanted, ctx.cwd);
			if (isSecretPath(place) || isSecretPath(resolve(ctx.cwd, wanted))) return { block: true, reason: "Key and .env files are not allowed" };
			// For a missing file Pi tries similar names, and those were not checked.
			if (event.toolName !== "write" && !existsSync(place)) return { block: true, reason: `There is no such file or folder: ${place}` };
			input.path = place; // the tool opens exactly the place that was checked
			const inside = isInside(place, realpathSync.native(ctx.cwd));
			if (["read", "ls", "find"].includes(event.toolName)) {
				return inside ? undefined : ask(ctx, `Outside the working folder: ${event.toolName}?`, place);
			}
			if (event.toolName === "grep") return ask(ctx, "Search inside files, key files too?", shorten(`${place}\n\n${JSON.stringify(event.input)}`));
			const where = inside ? place : `OUTSIDE THE WORKING FOLDER: ${place}`;
			const content = String((event.input as { content?: unknown }).content ?? "");
			const before = existsSync(place) ? `REPLACES THE WHOLE FILE: ${lines(readFileSync(place, "utf8"))} lines before` : "New file";
			const change = event.toolName === "write"
				? `${before}, ${lines(content)} lines after\n\n${content}`
				: JSON.stringify((event.input as { edits?: unknown }).edits, null, 2);
			return ask(ctx, event.toolName === "write" ? "Write this file?" : "Change this file?", shorten(`${where}\n\n${change}`));
		}

		return ask(ctx, `Use the tool ${event.toolName}?`, shorten(JSON.stringify(event.input, null, 2)));
	});
}
