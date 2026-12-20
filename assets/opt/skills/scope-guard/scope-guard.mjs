#!/usr/bin/env node
// scope: general
// scope-guard — Claude Code PreToolUse hook (Write | Edit | MultiEdit | NotebookEdit | Bash).
//
// The general level (the `claude-general` volume, mounted at /opt/claude-general)
// is loaded by every core and every project. Before anything is written there,
// this hook checks the file as it will be after the write :
//   - it carries the label `scope: general` (see labelProblem : a front-matter line,
//     top level or under `metadata:` ; `<!-- scope: general -->` for CLAUDE.md / MEMORY.md ;
//     a comment in the first 5 lines of a script) ;
//   - it names no project, core, account or private host (names list below) ;
//   - it holds no workspace path (`/workspace/…`, `apps/<name>`, `packages/<name>`) ;
//   - it holds no data : e-mail, token / key, IP address, private host name,
//     macOS home path.
// Refused : the call is denied and the reason, read by Claude, says what to do
// (strip, or write to the project memory). Volume read-only (CLAUDE_GENERAL=ro)
// or absent (off) : denied with « propose it to the user in text ».
//
// Paths are resolved through symlinks (`~/.claude/rules/general`, the skills
// linked into `~/.claude/skills/`), so a write through a link is checked too.
//
// Bash : a command that touches the volume is allowed when it only reads
// (cat, ls, grep, git status/log/diff…), redirections elsewhere included
// (`2>&1`, `2>/dev/null`, `>> /tmp/log`), or when it is a single heredoc write
// (`cat > <file> <<'EOF'`), whose body is checked like a Write. Anything else
// that touches the volume is denied, with « use Write / Edit ». Not covered :
// a path the command never spells (a variable, a script that writes on its
// own) ; the monthly sort re-checks every file of the volume for that.
//
// Names, at run time : the folders of <workspace>/apps, /packages, /products
// (when the core has them), plus <root>/.scope-guard/names — one sha256 of the
// lower-cased name per line, with its kind, fed by `--sync-names` at boot in
// every core, so a core with no /workspace/apps still knows the others' names
// and the volume holds no name in clear. <root>/.scope-guard/allow : names that
// are also plain words or image tools (vigia, signal…), never refused as words.
//
// Fail closed under the volume (a crash denies the write), open elsewhere.
// Exit is always 0 ; the decision travels in the JSON.
//
//   node scope-guard.mjs                      hook (stdin : PreToolUse payload)
//   node scope-guard.mjs --check <file> [--as <rel>]   one file, as if at <root>/<rel>
//   node scope-guard.mjs --check-dir <dir>    every file of <dir>, as if <dir> were the volume
//   node scope-guard.mjs --sync-names         hash this core's project folders into the names file
//   node scope-guard.mjs --add <kind> <name>  add one name (core, account, host, project)
//
// Env (tests) : SCOPE_GUARD_ROOT (default /opt/claude-general),
// SCOPE_GUARD_WORKSPACE (default /workspace).

import fs from 'node:fs'
import path from 'node:path'
import os from 'node:os'
import crypto from 'node:crypto'
import { fileURLToPath } from 'node:url'

export const ROOT = process.env.SCOPE_GUARD_ROOT || '/opt/claude-general'
export const WORKSPACE = process.env.SCOPE_GUARD_WORKSPACE || '/workspace'
const DEFAULT_ALLOW = ['vigia', 'signal', 'vscode', 'notifier']

// ---------------------------------------------------------------- paths

/** realpath of p, or of its nearest existing ancestor joined with the rest. */
export function realish(p) {
	let cur = path.resolve(p)
	const rest = []
	for (;;) {
		try {
			return path.join(fs.realpathSync(cur), ...rest)
		} catch {
			const parent = path.dirname(cur)
			if (parent === cur) return path.resolve(p)
			rest.unshift(path.basename(cur))
			cur = parent
		}
	}
}

export function relInRoot(p, root = ROOT) {
	const r = realish(root)
	const x = realish(p)
	if (x === r) return ''
	if (x.startsWith(r + path.sep)) return x.slice(r.length + 1)
	return null
}

function expandHome(p) {
	if (p === '~' || p.startsWith('~/')) return path.join(os.homedir(), p.slice(1))
	return p.replace(/^\$HOME(?=\/|$)/, os.homedir()).replace(/^\$\{HOME\}(?=\/|$)/, os.homedir())
}

// ---------------------------------------------------------------- names

const sha = s => crypto.createHash('sha256').update(s.toLowerCase()).digest('hex')

function readLines(file) {
	try {
		return fs.readFileSync(file, 'utf8').split('\n').map(l => l.trim()).filter(l => l && !l.startsWith('#'))
	} catch {
		return []
	}
}

function workspaceNames(ws) {
	const out = []
	for (const sub of ['apps', 'packages', 'products']) {
		let entries = []
		try { entries = fs.readdirSync(path.join(ws, sub), { withFileTypes: true }) } catch { continue }
		for (const e of entries) if (e.isDirectory() && !e.name.startsWith('.')) out.push(e.name)
	}
	return out
}

/** { hashes: { sha: kind }, allow: { lower name: true } } */
export function loadNames(root = ROOT, ws = WORKSPACE) {
	const allow = {}
	for (const a of DEFAULT_ALLOW) allow[a] = true
	for (const l of readLines(path.join(root, '.scope-guard', 'allow'))) allow[l.toLowerCase()] = true
	const hashes = {}
	for (const l of readLines(path.join(root, '.scope-guard', 'names'))) {
		const [h, kind = 'name'] = l.split(/\s+/)
		if (/^[0-9a-f]{64}$/.test(h)) hashes[h] = kind
	}
	for (const n of workspaceNames(ws)) if (!allow[n.toLowerCase()]) hashes[sha(n)] = 'project'
	for (const a in allow) delete hashes[sha(a)]
	return { hashes, allow }
}

// ---------------------------------------------------------------- checks

const lineOf = (text, index) => text.slice(0, index).split('\n').length

export function frontMatter(content) {
	const m = /^---\r?\n([\s\S]*?)\r?\n---\s*(\r?\n|$)/.exec(content)
	return m ? m[1] : null
}

const SCOPE_LINE = /^\s*scope:\s*["']?([\w-]+)["']?\s*$/m
const SCOPE_COMMENT = /<!--\s*scope:\s*general\s*-->/
const SCOPE_ANY_COMMENT = /(?:\/\/|#|<!--|\/\*|--)\s*scope:\s*general\b/

/** The label rule. Returns a problem string or null. */
export function labelProblem(rel, content) {
	const base = path.posix.basename(rel)
	const top = rel.split('/')[0]
	const fm = frontMatter(content)
	const fmScope = fm && SCOPE_LINE.exec(fm)
	if (fmScope && fmScope[1] !== 'general')
		return `label says "scope: ${fmScope[1]}" — only "scope: general" belongs in the general level`
	if (/\.md$/i.test(base)) {
		const needsFm = (top === 'memory' && base !== 'MEMORY.md') || (top === 'skills' && base === 'SKILL.md')
		if (fmScope) return null
		if (needsFm)
			return fm
				? 'missing label : add the line `scope: general` to the front-matter'
				: 'missing label : this file needs its front-matter (between `---` lines), with the line `scope: general`'
		const head = content.split('\n').slice(0, 5).join('\n')
		if (SCOPE_COMMENT.test(head)) return null
		return fm
			? 'missing label : add the line `scope: general` to the front-matter'
			: 'missing label : put `<!-- scope: general -->` on the first line (stripped before Claude reads it, 0 tokens)'
	}
	const head = content.split('\n').slice(0, 5).join('\n')
	if (SCOPE_ANY_COMMENT.test(head)) return null
	return 'missing label : put a comment `scope: general` in the first 5 lines (`// scope: general`, `# scope: general`)'
}

const PLACEHOLDER = /^(<|\*|\$|\{|…|\.\.\.|x$|X$|y$|name$|app$|pkg$|package$|project$|foo$)/

const PATTERNS = [
	{ kind: 'workspace path', re: /(?<![\w.-])\/workspace(?![\w-])/g },
	{ kind: 'workspace path', re: /projects\/-workspace(?![\w])/g },
	{ kind: 'project path', re: /(?<![\w.-])(?:apps|packages|products)\/([^\s/`'")\]]+)/g, keep: m => !PLACEHOLDER.test(m[1]) },
	{ kind: 'home path (user name)', re: /\/Users\/([A-Za-z0-9._-]+)/g, keep: m => !/^(Shared|you|me|user|name)$/i.test(m[1]) },
	{ kind: 'e-mail', re: /\b([A-Za-z0-9._%+-]+)@([A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,})\b/g,
		keep: m => !/^example\.(com|org|net)$/i.test(m[2]) && m[1].toLowerCase() !== 'git', secret: false },
	{ kind: 'token / key', re: /\bsk-ant-[A-Za-z0-9_-]{10,}/g, secret: true },
	{ kind: 'token / key', re: /\bgh[pousr]_[A-Za-z0-9]{20,}/g, secret: true },
	{ kind: 'token / key', re: /\bgithub_pat_[A-Za-z0-9_]{20,}/g, secret: true },
	{ kind: 'token / key', re: /\bAKIA[0-9A-Z]{16}\b/g, secret: true },
	{ kind: 'token / key', re: /\bxox[abprs]-[A-Za-z0-9-]{10,}/g, secret: true },
	{ kind: 'token / key', re: /\beyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{5,}/g, secret: true },
	{ kind: 'token / key', re: /-----BEGIN [A-Z ]*PRIVATE KEY-----/g, secret: true },
	{ kind: 'token / key', re: /\b(?:token|secret|password|passwd|api[_-]?key|auth[_.-]?token)\b["']?\s*[:=]\s*["']?([A-Za-z0-9+/_=.-]{12,})/gi,
		keep: m => /\d/.test(m[1]) && /[A-Za-z]/.test(m[1]), secret: true },
	{ kind: 'IP address', re: /(?<![\w.])(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})(?![\w.]*\d)/g,
		keep: m => {
			const o = m.slice(1, 5).map(Number)
			if (o.some(n => n > 255)) return false
			const s = o.join('.')
			return !(o[0] === 127 || s === '0.0.0.0' || s === '255.255.255.255' ||
				/^(192\.0\.2|198\.51\.100|203\.0\.113)\./.test(s))
		} },
	{ kind: 'private host name', re: /\b[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.(?:local|lan|internal|home\.arpa|ts\.net|localdomain)(?![\w/-]|\.\w)/gi,
		keep: m => !/^(host|gateway)\.docker\.internal$/i.test(m[0]) },
]

const mask = s => (s.length <= 8 ? s.slice(0, 2) : s.slice(0, 6)) + '…'

/** Every problem of `content` written at <root>/<rel>. [] = accepted. */
export function checkContent(rel, content, names = loadNames()) {
	const problems = []
	if (!content.trim()) return problems // an empty file (.gitkeep) carries nothing
	const label = labelProblem(rel, content)
	if (label) problems.push({ kind: 'label', text: label })
	for (const p of PATTERNS) {
		p.re.lastIndex = 0
		let m
		while ((m = p.re.exec(content))) {
			if (p.keep && !p.keep(m)) continue
			problems.push({ kind: p.kind, line: lineOf(content, m.index), text: p.secret ? mask(m[0]) : m[0] })
		}
	}
	const seen = {}
	const tokenRe = /[A-Za-z0-9][A-Za-z0-9_.-]*/g
	let m
	while ((m = tokenRe.exec(content))) {
		const tok = m[0].replace(/[._-]+$/, '')
		const cands = tok.includes('.') ? [tok, ...tok.split('.')] : [tok]
		for (const c of cands) {
			const low = c.toLowerCase()
			if (c.length < 2 || seen[low] || names.allow[low]) continue
			const kind = names.hashes[sha(c)]
			if (kind) {
				seen[low] = true
				problems.push({ kind: `${kind} name`, line: lineOf(content, m.index), text: c })
			}
		}
	}
	return problems
}

// ---------------------------------------------------------------- messages

/** autoMemoryDirectory as Claude Code reads it : the repository's .claude/settings.local.json or
 *  settings.json (from cwd up to the first folder with a .git), then ~/.claude/settings.json. */
export function autoMemoryDir(cwd) {
	const files = []
	for (let d = cwd ? path.resolve(cwd) : null; d; ) {
		files.push(path.join(d, '.claude', 'settings.local.json'), path.join(d, '.claude', 'settings.json'))
		const up = path.dirname(d)
		if (up === d || fs.existsSync(path.join(d, '.git'))) break
		d = up
	}
	files.push(path.join(os.homedir(), '.claude', 'settings.json'))
	for (const f of files) {
		let v
		try { v = JSON.parse(fs.readFileSync(f, 'utf8')).autoMemoryDirectory } catch { continue }
		if (typeof v === 'string' && v.trim()) return expandHome(v.trim()).replace(/\/+$/, '') + '/'
	}
	return null
}

function projectMemory(payload) {
	const auto = payload && autoMemoryDir(payload.cwd)
	if (auto) return auto
	if (payload && payload.transcript_path) return path.join(path.dirname(payload.transcript_path), 'memory') + '/'
	return 'the auto-memory folder of this project (~/.claude/projects/<project>/memory/)'
}

export function refusal(rel, problems, payload, root = ROOT) {
	const onlyLabel = problems.every(p => p.kind === 'label')
	const lines = problems.map(p => p.kind === 'label' ? `  - ${p.text}` : `  - line ${p.line} : ${p.kind} « ${p.text} »`)
	const out = [
		`scope-guard : refused. ${root}/${rel} is the general level, loaded in every core and project ; nothing was written.`,
		...lines,
		'What to do :',
	]
	if (onlyLabel) {
		out.push('  - add the label above and write again.')
	} else {
		out.push(
			'  - if it would be true in a project that does not exist yet : rewrite it without the name, path or data',
			'    (« a project », `apps/<app>`, `<host>`, `<token>`), with the label `scope: general`, write again ;',
			`  - if it belongs to this project or this workshop : write it to the project memory instead, ${projectMemory(payload)}`,
			'    (one file + its line in that MEMORY.md).',
		)
	}
	out.push('  - never route around this guard (Bash, another path) : the general level is shared and backed up.')
	return out.join('\n')
}

function readOnlyMessage(root, rel) {
	return `scope-guard : ${root} is read-only in this core (CLAUDE_GENERAL=ro) ; nothing was written and a retry fails the same way. ` +
		`Propose it to the user in text : say it is meant for the general level (${rel || 'the file'}), and give the full text in your reply.`
}

function absentMessage(root) {
	return `scope-guard : this core has no general level (${root} absent, CLAUDE_GENERAL=off) ; nothing was written. ` +
		'Write it to the project memory if it belongs to this project, or propose it to the user in text.'
}

const BASH_WRITE = root =>
	`scope-guard : this command changes files under the general level (${root}) and the guard cannot read what it writes ; it was not run. ` +
	'Use the Write or Edit tool on the file instead (the guard checks the result), or a single `cat > <file> <<\'EOF\'` heredoc. ' +
	'A move, merge or deletion of a general memory is proposed to the user as a batch (the memory-sort page), never done from Bash.'

// ---------------------------------------------------------------- tool inputs

function applyEdit(text, oldS, newS, all) {
	if (typeof oldS !== 'string' || typeof newS !== 'string') return text
	if (oldS === '') return newS + text
	if (!text.includes(oldS)) return null
	return all ? text.split(oldS).join(newS) : text.replace(oldS, () => newS)
}

/** The file content after the tool call, or null when the tool would fail anyway. */
export function contentAfter(tool, input, real) {
	let current = ''
	try { current = fs.readFileSync(real, 'utf8') } catch {}
	if (tool === 'Write') return typeof input.content === 'string' ? input.content : ''
	if (tool === 'Edit') return applyEdit(current, input.old_string, input.new_string, input.replace_all)
	if (tool === 'MultiEdit') {
		let t = current
		for (const e of input.edits || []) {
			t = applyEdit(t, e.old_string, e.new_string, e.replace_all)
			if (t === null) return null
		}
		return t
	}
	return null
}

// ---------------------------------------------------------------- bash

/** Quote-aware split into segments (; && || | newline) of words. Heredoc bodies are cut off first. */
function segments(cmd) {
	const segs = []
	let words = [], cur = '', started = false, quote = ''
	const pushWord = () => { if (started) words.push(cur); cur = ''; started = false }
	const pushSeg = () => { pushWord(); if (words.length) segs.push(words); words = [] }
	for (let i = 0; i < cmd.length; i++) {
		const ch = cmd[i]
		if (quote) {
			if (ch === quote) quote = ''
			else cur += ch
			continue
		}
		if (ch === '"' || ch === "'") { quote = ch; started = true; continue }
		if (ch === '\\' && i + 1 < cmd.length) { cur += cmd[++i]; started = true; continue }
		if (ch === ';' || ch === '\n' || ch === '|' || (ch === '&' && cmd[i + 1] === '&')) {
			if (ch === '&' || (ch === '|' && cmd[i + 1] === '|')) i++
			pushSeg()
			continue
		}
		if (ch === '>' || ch === '<') {
			pushWord()
			let op = ch
			while (cmd[i + 1] === '>' || cmd[i + 1] === '<' || cmd[i + 1] === '&') op += cmd[++i]
			words.push(op)
			continue
		}
		if (ch === ' ' || ch === '\t') { pushWord(); continue }
		cur += ch
		started = true
	}
	pushSeg()
	return segs
}

const READ_CMDS = {}
for (const c of ['cat', 'less', 'more', 'head', 'tail', 'grep', 'egrep', 'fgrep', 'rg', 'ls', 'tree', 'wc', 'diff',
	'cmp', 'stat', 'file', 'du', 'realpath', 'readlink', 'basename', 'dirname', 'jq', 'sort', 'uniq', 'cut', 'echo', 'printf',
	'test', '[', 'true', 'cd', 'pwd', 'md5sum', 'sha256sum', 'shasum', 'column', 'nl', 'tr']) READ_CMDS[c] = true
const GIT_READ = ['status', 'log', 'diff', 'show', 'ls-files', 'blame', 'rev-parse', 'grep', 'shortlog', 'describe', 'cat-file']

function isReadSegment(w) {
	let i = 0
	while (i < w.length && /^[A-Za-z_][A-Za-z0-9_]*=/.test(w[i])) i++
	const c = path.basename(w[i] || '')
	const args = w.slice(i + 1)
	if (args.some(a => /^>/.test(a))) return false
	if (c === 'sed') return !args.some(a => /^-[a-zA-Z]*i/.test(a) || a === '--in-place')
	if (c === 'find') return !args.some(a => ['-delete', '-exec', '-execdir', '-fprint', '-fprintf', '-ok'].includes(a))
	if (c === 'sort') return !args.some(a => /^-[a-zA-Z]*o/.test(a) || a.startsWith('--output'))
	if (c === 'awk') return true
	if (c === 'git') {
		let j = 0
		while (j < args.length && args[j].startsWith('-')) j += ['-C', '-c', '--git-dir', '--work-tree'].includes(args[j]) ? 2 : 1
		return GIT_READ.includes(args[j])
	}
	if (c === 'node') {
		const script = path.basename(args[0] || '')
		if (script === 'scope-guard.mjs') return ['--check', '--check-dir'].includes(args[1])
		if (script === 'memory-sort.mjs') return !args.includes('--apply')
		return false
	}
	return READ_CMDS[c] === true
}

const isRedirect = w => /^[<>&]+$/.test(w) && /[<>]/.test(w)

/** A segment's words without its redirections, and the files its `>` redirections write. */
function splitRedirects(w) {
	const words = [], targets = []
	for (let k = 0; k < w.length; k++) {
		if (!isRedirect(w[k])) { words.push(w[k]); continue }
		if (words.length && /^\d+$/.test(words[words.length - 1])) words.pop() // the fd of `2>`
		const op = w[k], target = w[++k]
		if (target === undefined) continue
		if (op.includes('>') && !(op.endsWith('&') && /^(\d+|-)$/.test(target))) targets.push(target)
	}
	return { words, targets }
}

const HEREDOC = /^\s*(?:cat|tee)\s+(?:(>>?)\s*(\S+)\s+<<-?\s*(['"]?)(\w+)\3|<<-?\s*(['"]?)(\w+)\5\s+(>>?)\s*(\S+))[^\n]*\n([\s\S]*?)\n(\4|\6)\s*$/

/** { decision: 'allow' | 'deny', reason?, rel? } for a Bash command ; null when it does not touch the volume. */
export function checkBash(cmd, cwd, root = ROOT, names) {
	if (typeof cmd !== 'string') return null
	const r = realish(root)
	const cwdIn = cwd && relInRoot(cwd, root) !== null
	if (!cwdIn && !cmd.includes(root) && !cmd.includes(r) && !cmd.includes('claude-general') && !/\.claude\/(rules|skills)\b/.test(cmd)) return null
	const resolve = (word, base) => realish(path.resolve(base, expandHome(word)))
	const h = HEREDOC.exec(cmd)
	if (h) {
		const op = h[1] || h[7]
		const target = h[2] || h[8]
		const rel = relInRoot(resolve(target, cwd || '/'), root)
		if (rel !== null) {
			let content = h[9]
			if (op === '>>') { try { content = fs.readFileSync(resolve(target, cwd || '/'), 'utf8') + content + '\n' } catch {} }
			return { kind: 'write', rel, content }
		}
	}
	let base = cwd || '/'
	let touched = false
	for (const seg of segments(cmd)) {
		const { words: w, targets } = splitRedirects(seg)
		let segBase = base
		if (w[0] === 'cd' && w[1]) { base = resolve(w[1], base); segBase = base }
		if (targets.some(t => relInRoot(resolve(t, segBase), root) !== null)) return { kind: 'deny', reason: BASH_WRITE(root) }
		const inVolume = relInRoot(segBase, root) !== null ||
			w.some(word => /[/~]/.test(word) && relInRoot(resolve(word.replace(/^[<>&0-9]+/, ''), segBase), root) !== null)
		if (!inVolume) continue
		touched = true
		if (!isReadSegment(w)) return { kind: 'deny', reason: BASH_WRITE(root) }
	}
	return touched ? { kind: 'read' } : null
}

// ---------------------------------------------------------------- hook

function deny(reason) {
	process.stdout.write(JSON.stringify({
		hookSpecificOutput: { hookEventName: 'PreToolUse', permissionDecision: 'deny', permissionDecisionReason: reason },
	}))
	process.exit(0)
}

function writable(root) {
	try { fs.accessSync(realish(root), fs.constants.W_OK); return true } catch { return false }
}

function decideWrite(rel, content, payload, root) {
	if (!fs.existsSync(root)) return absentMessage(root)
	if (!writable(root)) return readOnlyMessage(root, rel)
	const top = rel.split('/')[0]
	if (top === '.git' || top === '.scope-guard')
		return `scope-guard : ${root}/${top} is managed by its tools (the end-of-session backup, \`scope-guard.mjs --add\`), not edited by hand ; nothing was written.`
	if (content === null) return null // the tool fails on its own (old_string not found)
	const problems = checkContent(rel, content, loadNames(root))
	return problems.length ? refusal(rel, problems, payload, root) : null
}

export function main(payload, root = ROOT) {
	let underRoot = false
	try {
		if (!payload || typeof payload !== 'object') return null
		const tool = payload.tool_name
		const input = payload.tool_input || {}
		if (tool === 'Bash') {
			if (!fs.existsSync(root)) {
				if (typeof input.command === 'string' && input.command.includes(root)) underRoot = true
			}
			const b = checkBash(input.command, payload.cwd, root)
			if (!b) return null
			underRoot = true
			if (b.kind === 'read') return null
			if (b.kind === 'deny') return fs.existsSync(root) && !writable(root) ? readOnlyMessage(root, '') : b.reason
			return decideWrite(b.rel, b.content, payload, root)
		}
		if (!['Write', 'Edit', 'MultiEdit', 'NotebookEdit'].includes(tool)) return null
		const file = input.file_path || input.notebook_path
		if (typeof file !== 'string') return null
		const rel = relInRoot(file, root)
		if (rel === null) return null
		underRoot = true
		if (tool === 'NotebookEdit')
			return fs.existsSync(root) && !writable(root) ? readOnlyMessage(root, rel) : 'scope-guard : no notebook belongs in the general level ; nothing was written.'
		return decideWrite(rel, contentAfter(tool, input, realish(file)), payload, root)
	} catch (e) {
		if (underRoot) return `scope-guard : the guard failed (${e && e.message}) ; nothing was written under ${root}. Tell the user, and keep the text in your reply.`
		return null
	}
}

// ---------------------------------------------------------------- CLI

function walk(dir, out = [], base = dir) {
	for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
		if (e.name === '.git' || e.name === '.scope-guard' || e.name === 'node_modules') continue
		const p = path.join(dir, e.name)
		if (e.isDirectory()) walk(p, out, base)
		else if (e.isFile()) out.push(path.relative(base, p))
	}
	return out
}

function cli(argv) {
	const names = loadNames()
	if (argv[0] === '--check' || argv[0] === '--check-dir') {
		const files = argv[0] === '--check'
			? [[argv[1], argv[2] === '--as' ? argv[3] : path.basename(argv[1])]]
			: walk(argv[1]).sort().map(rel => [path.join(argv[1], rel), rel.split(path.sep).join('/')])
		let failed = 0
		for (const [file, rel] of files) {
			const problems = checkContent(rel, fs.readFileSync(file, 'utf8'), names)
			if (problems.length) failed++
			console.log(`${problems.length ? 'REFUSED' : 'ok     '} ${rel}`)
			for (const p of problems) console.log(`          ${p.line ? `l.${p.line} ` : ''}${p.kind} : ${p.text}`)
		}
		console.log(`${files.length - failed}/${files.length} pass`)
		return failed ? 1 : 0
	}
	if (argv[0] === '--sync-names' || argv[0] === '--add') {
		const file = path.join(ROOT, '.scope-guard', 'names')
		const have = {}
		const existing = readLines(file)
		for (const l of existing) have[l.split(/\s+/)[0]] = true
		const add = argv[0] === '--add' ? [[argv[2], argv[1]]] : workspaceNames(WORKSPACE).map(n => [n, 'project'])
		const lines = add.filter(([n]) => n && !names.allow[n.toLowerCase()] && !have[sha(n)]).map(([n, k]) => `${sha(n)} ${k}`)
		fs.mkdirSync(path.dirname(file), { recursive: true })
		if (lines.length) fs.appendFileSync(file, lines.join('\n') + '\n')
		console.log(`scope-guard : ${lines.length} name(s) added, ${existing.length + lines.length} in ${file}`)
		return 0
	}
	console.error('usage : scope-guard.mjs [--check <file> [--as <rel>] | --check-dir <dir> | --sync-names | --add <kind> <name>]')
	return 2
}

if (process.argv[1] && fs.realpathSync(process.argv[1]) === fileURLToPath(import.meta.url)) {
	if (process.argv.length > 2) process.exit(cli(process.argv.slice(2)))
	let payload = null
	try { payload = JSON.parse(fs.readFileSync(0, 'utf8')) } catch {}
	const reason = main(payload)
	if (reason) deny(reason)
	process.exit(0)
}
