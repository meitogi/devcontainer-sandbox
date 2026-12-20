#!/usr/bin/env node
// Tests of assets/opt/skills/scope-guard/scope-guard.mjs : the hook is spawned as Claude Code
// would (PreToolUse JSON on stdin), on a fixture volume and workspace in /tmp.
//   node test/scope-guard/hook.test.mjs
import fs from 'node:fs'
import path from 'node:path'
import os from 'node:os'
import crypto from 'node:crypto'
import { spawnSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'

const HERE = path.dirname(fileURLToPath(import.meta.url))
const HOOK = path.resolve(HERE, '../../assets/opt/skills/scope-guard/scope-guard.mjs')
const T = fs.mkdtempSync(path.join(os.tmpdir(), 'scope-guard-'))
const ROOT = path.join(T, 'claude-general')
const RO = path.join(T, 'claude-general-ro')
const WS = path.join(T, 'workspace')
const HOME = path.join(T, 'home')
const sha = s => crypto.createHash('sha256').update(s.toLowerCase()).digest('hex')

for (const d of ['memory', 'rules/stacks', 'skills/orchestrate', 'hooks', '.scope-guard']) fs.mkdirSync(path.join(ROOT, d), { recursive: true })
for (const a of ['apps/shop-web', 'apps/course-site', 'packages/signal', 'packages/vigia']) fs.mkdirSync(path.join(WS, a), { recursive: true })
fs.writeFileSync(path.join(ROOT, '.scope-guard/names'), `${sha('Orion')} core\n${sha('someone42')} account\n`)
fs.mkdirSync(path.join(HOME, '.claude/skills'), { recursive: true })
fs.symlinkSync(path.join(ROOT, 'skills/orchestrate'), path.join(HOME, '.claude/skills/orchestrate'))
fs.mkdirSync(path.join(RO, 'memory'), { recursive: true })
fs.chmodSync(path.join(RO, 'memory'), 0o555)
fs.chmodSync(RO, 0o555)
// Some file systems ignore the mode for the owner (a virtiofs bind mount as TMPDIR) :
// the read-only cases cannot be told apart there and are skipped.
let roEnforced = true
try { fs.writeFileSync(path.join(RO, 'memory/.probe'), ''); fs.rmSync(path.join(RO, 'memory/.probe')); roEnforced = false } catch {}

const CLEAN = '---\nname: say-tokens\ndescription: "write tokens, not jetons"\nmetadata:\n  type: feedback\n  scope: general\n---\n\nWrite "tokens" in French text for Sam.\n'
fs.writeFileSync(path.join(ROOT, 'memory/say-tokens.md'), CLEAN)
const AUTOMEM = path.join(T, 'claude-memory/apps/shop-web')
fs.mkdirSync(path.join(WS, 'apps/shop-web/.claude'), { recursive: true })
fs.writeFileSync(path.join(WS, 'apps/shop-web/.claude/settings.local.json'), JSON.stringify({ autoMemoryDirectory: AUTOMEM }))
fs.writeFileSync(path.join(ROOT, 'rules/stacks/.gitkeep'), '')

function run(payload, root = ROOT) {
	const r = spawnSync('node', [HOOK], {
		input: JSON.stringify({ hook_event_name: 'PreToolUse', cwd: '/tmp', transcript_path: '/home/node/.claude/projects/-workspace/s.jsonl', ...payload }),
		env: { ...process.env, SCOPE_GUARD_ROOT: root, SCOPE_GUARD_WORKSPACE: WS, HOME },
		encoding: 'utf8',
	})
	if (r.status !== 0) throw new Error(`exit ${r.status} ${r.stderr}`)
	if (!r.stdout) return { decision: 'allow', reason: '' }
	const o = JSON.parse(r.stdout).hookSpecificOutput
	return { decision: o.permissionDecision, reason: o.permissionDecisionReason }
}
const write = (rel, content, root = ROOT) => run({ tool_name: 'Write', tool_input: { file_path: path.join(root, rel), content } }, root)
const bash = (command, cwd = '/tmp') => run({ tool_name: 'Bash', tool_input: { command }, cwd })
const mem = body => `---\nname: x\ndescription: "x"\nmetadata:\n  type: feedback\n  scope: general\n---\n\n${body}\n`

const cases = [
	// [title, ('ro' : needs the read-only mode,) () => result, expected decision, text the reason must contain]
	['memory, labelled, generic', () => write('memory/a.md', mem('Every script shows progress.')), 'allow'],
	['memory without label', () => write('memory/a.md', '---\nname: x\nmetadata:\n  type: feedback\n---\nbody\n'), 'deny', 'missing label'],
	['memory naming a project folder (from ls apps)', () => write('memory/a.md', mem('In shop-web the rooms live in the game.')), 'deny', '« shop-web »'],
	['memory with a /workspace path', () => write('memory/a.md', mem('See /workspace/notes/x.md.')), 'deny', 'workspace path'],
	['rule with apps/<real name>', () => write('rules/plans.md', '---\nscope: general\n---\nPlans live in apps/course-site/plans.\n'), 'deny', 'apps/course-site'],
	['rule with apps/<app> placeholder', () => write('rules/plans.md', '---\nscope: general\n---\nA one-app plan lives in apps/<app>/plans/.\n'), 'allow'],
	['stack rule with paths: + metadata label', () => write('rules/stacks/rust.md', '---\npaths:\n  - "**/*.rs"\nmetadata:\n  scope: general\n---\nRun cargo clippy.\n'), 'allow'],
	['e-mail address', () => write('memory/a.md', mem('Commit as dev@acme.fr.')), 'deny', 'e-mail'],
	['example.com e-mail is fine', () => write('memory/a.md', mem('Use user@example.com in tests.')), 'allow'],
	['API token (masked in the reason)', () => write('memory/a.md', mem('key sk-ant-api03-AbCdEfGhIjKlMnOp')), 'deny', 'sk-ant…'],
	['password assignment', () => write('memory/a.md', mem('auth.token = "f3a9c2b17e4d8a6b"')), 'deny', 'token / key'],
	['LAN IP address', () => write('memory/a.md', mem('The VPS answers on 192.168.1.20.')), 'deny', 'IP address'],
	['loopback IP + port is fine', () => write('memory/a.md', mem('The relay listens on 127.0.0.1:25410.')), 'allow'],
	['private host name', () => write('memory/a.md', mem('ssh to studio.local first')), 'deny', 'private host name'],
	['host.docker.internal is fine', () => write('memory/a.md', mem('Reach the host at host.docker.internal.')), 'allow'],
	['macOS home path (user name)', () => write('memory/a.md', mem('Open /Users/sam/Downloads.')), 'deny', 'home path'],
	['core name from the hashed names file', () => write('memory/a.md', mem('Orion has its own core.')), 'deny', '« Orion »'],
	['account name from the hashed names file', () => write('memory/a.md', mem('Repos of someone42.')), 'deny', 'account name'],
	['allowed word that is also a package (signal, vigia)', () => write('memory/a.md', mem('Send a signal ; VigIA shows it.')), 'allow'],
	['label scope: project', () => write('memory/a.md', '---\nname: x\nmetadata:\n  scope: project\n---\nbody\n'), 'deny', 'scope: project'],
	['CLAUDE.md with the comment label', () => write('CLAUDE.md', '<!-- scope: general -->\n# General rules\n\n- Short answers.\n'), 'allow'],
	['CLAUDE.md without label', () => write('CLAUDE.md', '# General rules\n'), 'deny', '<!-- scope: general -->'],
	['SKILL.md without metadata', () => write('skills/orchestrate/SKILL.md', '---\nname: orchestrate\ndescription: x\n---\nbody\n'), 'deny', 'missing label'],
	['SKILL.md with metadata.scope', () => write('skills/orchestrate/SKILL.md', '---\nname: orchestrate\ndescription: x\nmetadata:\n  scope: general\n---\nbody\n'), 'allow'],
	['script with # scope: general', () => write('hooks/x.sh', '#!/bin/sh\n# scope: general\necho ok\n'), 'allow'],
	['script without label', () => write('hooks/x.sh', '#!/bin/sh\necho ok\n'), 'deny', 'first 5 lines'],
	['Edit adding a project name to a clean file', () => run({ tool_name: 'Edit', tool_input: { file_path: path.join(ROOT, 'memory/say-tokens.md'), old_string: 'for Sam.', new_string: 'for Sam, in course-site.' } }), 'deny', 'course-site'],
	['Edit keeping the file clean', () => run({ tool_name: 'Edit', tool_input: { file_path: path.join(ROOT, 'memory/say-tokens.md'), old_string: 'for Sam.', new_string: 'for Sam, everywhere.' } }), 'allow'],
	['Edit removing the label', () => run({ tool_name: 'Edit', tool_input: { file_path: path.join(ROOT, 'memory/say-tokens.md'), old_string: '  scope: general\n', new_string: '' } }), 'deny', 'missing label'],
	['MultiEdit, second edit adds a path', () => run({ tool_name: 'MultiEdit', tool_input: { file_path: path.join(ROOT, 'memory/say-tokens.md'), edits: [{ old_string: 'Sam', new_string: 'Sam' }, { old_string: 'French', new_string: 'French (see packages/vigia)' }] } }), 'deny', 'packages/vigia'],
	['Write through the ~/.claude/skills symlink', () => run({ tool_name: 'Write', tool_input: { file_path: path.join(HOME, '.claude/skills/orchestrate/SKILL.md'), content: '---\nname: o\nmetadata:\n  scope: general\n---\nPlans of shop-web.\n' } }), 'deny', 'shop-web'],
	['Write outside the volume is not checked', () => run({ tool_name: 'Write', tool_input: { file_path: path.join(T, 'elsewhere.md'), content: 'shop-web /workspace/apps/x' } }), 'allow'],
	['read-only volume', 'ro', () => write('memory/a.md', mem('Every script shows progress.'), RO), 'deny', 'Propose it to the user in text'],
	['volume absent (off)', () => write('memory/a.md', mem('x'), path.join(T, 'absent')), 'deny', 'no general level'],
	['.scope-guard is not edited by hand', () => write('.scope-guard/names', 'x'), 'deny', 'managed by its tools'],
	['NotebookEdit refused', () => run({ tool_name: 'NotebookEdit', tool_input: { notebook_path: path.join(ROOT, 'x.ipynb'), new_source: 'x' } }), 'deny', 'notebook'],
	['Bash : cat of a general memory', () => bash(`cat ${ROOT}/memory/say-tokens.md`), 'allow'],
	['Bash : grep | head over the volume', () => bash(`grep -rn tokens ${ROOT}/memory | head -5`), 'allow'],
	['Bash : git status in the volume', () => bash(`git -C ${ROOT} status --short`), 'allow'],
	['Bash : cd into the volume then git log', () => bash(`cd ${ROOT} && git log --oneline -3`), 'allow'],
	['Bash : echo > into the volume', () => bash(`echo hi > ${ROOT}/memory/b.md`), 'deny', 'Use the Write or Edit tool'],
	['Bash : sed -i in the volume', () => bash(`sed -i 's/a/b/' ${ROOT}/memory/say-tokens.md`), 'deny', 'Use the Write or Edit tool'],
	['Bash : cp into the volume', () => bash(`cp /tmp/x.md ${ROOT}/memory/`), 'deny', 'Use the Write or Edit tool'],
	['Bash : rm in the volume', () => bash(`rm ${ROOT}/memory/say-tokens.md`), 'deny', 'memory-sort page'],
	['Bash : cd into the volume then touch', () => bash(`cd ${ROOT} && touch memory/z.md`), 'deny', 'Use the Write or Edit tool'],
	['Bash : cwd in the volume, git add', () => bash('git add -A', ROOT), 'deny', 'Use the Write or Edit tool'],
	['Bash : clean heredoc write', () => bash(`cat > ${ROOT}/memory/h.md <<'EOF'\n${mem('Every script shows progress.').trimEnd()}\nEOF`), 'allow'],
	['Bash : heredoc write naming a project', () => bash(`cat > ${ROOT}/memory/h.md <<'EOF'\n${mem('shop-web rooms').trimEnd()}\nEOF`), 'deny', 'shop-web'],
	['Bash : tee through the skills symlink', () => bash(`echo x | tee ~/.claude/skills/orchestrate/SKILL.md`), 'deny', 'Use the Write or Edit tool'],
	['Bash : unrelated command', () => bash('ls /workspace/apps && echo shop-web'), 'allow'],
	['Bash : read with 2>&1', () => bash(`ls ${ROOT}/memory 2>&1`), 'allow'],
	['Bash : read with 2>/dev/null', () => bash(`git -C ${ROOT} log --oneline -1 2>/dev/null`), 'allow'],
	['Bash : read appended to a file elsewhere', () => bash(`grep -c scope ${ROOT}/memory/say-tokens.md >> ${T}/out.log`), 'allow'],
	['Bash : read through the skills link, 2>&1 | head', () => bash(`ls -la ~/.claude/skills/orchestrate/ 2>&1 | head`), 'allow'],
	['Bash : 2>&1 does not hide a write into the volume', () => bash(`ls /tmp > ${ROOT}/memory/b.md 2>&1`), 'deny', 'Use the Write or Edit tool'],
	['Bash : stderr redirected into the volume', () => bash(`ls /tmp 2> ${ROOT}/memory/err.md`), 'deny', 'Use the Write or Edit tool'],
	['Bash : sort -o into the volume', () => bash(`sort -o ${ROOT}/memory/say-tokens.md ${ROOT}/memory/say-tokens.md`), 'deny', 'Use the Write or Edit tool'],
	['empty .gitkeep is fine', () => write('rules/.gitkeep', ''), 'allow'],
	['refusal hint follows autoMemoryDirectory', () => run({ tool_name: 'Write', cwd: path.join(WS, 'apps/shop-web'), tool_input: { file_path: path.join(ROOT, 'memory/a.md'), content: mem('See /workspace/x.') } }), 'deny', `${AUTOMEM}/`],
	['refusal hint without autoMemoryDirectory : the transcript folder', () => write('memory/a.md', mem('See /workspace/x.')), 'deny', '/home/node/.claude/projects/-workspace/memory/'],
	['Bash : write into a read-only volume', 'ro', () => run({ tool_name: 'Bash', tool_input: { command: `echo x > ${RO}/memory/b.md` }, cwd: '/tmp' }, RO), 'deny', 'Propose it to the user in text'],
]

let pass = 0, skipped = 0
for (const c of cases) {
	const ro = c[1] === 'ro'
	if (ro) c.splice(1, 1)
	if (ro && !roEnforced) {
		skipped++
		console.log(`  – ${c[0]} (skipped: ${os.tmpdir()} ignores chmod 555 for its owner)`)
		continue
	}
	const [title, fn, want, text] = c
	let got
	try { got = fn() } catch (e) { got = { decision: 'error', reason: e.message } }
	const ok = got.decision === want && (!text || got.reason.includes(text))
	if (ok) pass++
	console.log(`${ok ? 'ok  ' : 'FAIL'} ${want.padEnd(5)} ${title}${ok ? '' : `\n       got ${got.decision} : ${got.reason}`}`)
}

// --sync-names writes hashes only : no project name in clear in the volume.
const s = spawnSync('node', [HOOK, '--sync-names'], { env: { ...process.env, SCOPE_GUARD_ROOT: ROOT, SCOPE_GUARD_WORKSPACE: WS }, encoding: 'utf8' })
const namesFile = fs.readFileSync(path.join(ROOT, '.scope-guard/names'), 'utf8')
const syncOk = s.status === 0 && namesFile.includes(sha('shop-web')) && !/shop-web|course-site/.test(namesFile) && !namesFile.includes(sha('signal'))
if (syncOk) pass++
console.log(`${syncOk ? 'ok  ' : 'FAIL'} sync  --sync-names stores sha256 only, skips allowed words (${s.stdout.trim()})`)

// A core with no workspace still refuses a synced name (from the hashed file).
const r = spawnSync('node', [HOOK], {
	input: JSON.stringify({ tool_name: 'Write', tool_input: { file_path: path.join(ROOT, 'memory/c.md'), content: mem('course-site exos') } }),
	env: { ...process.env, SCOPE_GUARD_ROOT: ROOT, SCOPE_GUARD_WORKSPACE: path.join(T, 'no-workspace') }, encoding: 'utf8',
})
const coreOk = r.stdout.includes('"deny"') && r.stdout.includes('course-site')
if (coreOk) pass++
console.log(`${coreOk ? 'ok  ' : 'FAIL'} deny  core without /workspace/apps refuses a name synced by another core`)

// --check-dir skips nothing but passes an empty file (.gitkeep keeps an empty folder in git).
const cd = spawnSync('node', [HOOK, '--check-dir', ROOT], { env: { ...process.env, SCOPE_GUARD_ROOT: ROOT, SCOPE_GUARD_WORKSPACE: WS }, encoding: 'utf8' })
const cdOk = cd.stdout.includes('ok      rules/stacks/.gitkeep')
if (cdOk) pass++
console.log(`${cdOk ? 'ok  ' : 'FAIL'} check --check-dir passes an empty .gitkeep (${cd.stdout.trim().split('\n').pop()})`)

const total = cases.length + 3 - skipped
console.log(`\n${pass}/${total} pass${skipped ? ` | – ${skipped} skipped` : ''}`)
fs.chmodSync(RO, 0o755)
fs.chmodSync(path.join(RO, 'memory'), 0o755)
fs.rmSync(T, { recursive: true, force: true })
process.exit(pass === total ? 0 : 1)
