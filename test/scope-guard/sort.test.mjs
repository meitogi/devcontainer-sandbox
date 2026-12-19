#!/usr/bin/env node
// Tests of assets/opt/skills/scope-guard/memory-sort.mjs on a fixture volume in /tmp :
// each kind of proposal once, the card format, and --due (silent / one line).
//   node test/scope-guard/sort.test.mjs
import fs from 'node:fs'
import path from 'node:path'
import os from 'node:os'
import { spawnSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'

const SORT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../assets/opt/skills/scope-guard/memory-sort.mjs')
const T = fs.mkdtempSync(path.join(os.tmpdir(), 'memory-sort-'))
const ROOT = path.join(T, 'claude-general')
const WS = path.join(T, 'workspace')
const OUT = path.join(T, 'plans/memory-sort/questions')
fs.mkdirSync(path.join(ROOT, 'memory'), { recursive: true })
fs.mkdirSync(path.join(ROOT, 'rules'), { recursive: true })
fs.mkdirSync(path.join(WS, 'apps/shop-web'), { recursive: true })
fs.mkdirSync(path.dirname(OUT), { recursive: true })

const mem = (name, desc, body, scope = true) => fs.writeFileSync(path.join(ROOT, 'memory', `${name}.md`),
	`---\nname: ${name}\ndescription: "${desc}"\nmetadata:\n  type: feedback\n${scope ? '  scope: general\n' : ''}---\n\n${body}\n`)
mem('say-tokens', 'French text says tokens, never jetons', 'Write "tokens" in French docs and replies, not "jetons".\n\n**Why:** a bench report said jetons.')
mem('tokens-in-french', 'in French reports write tokens, the word jetons is not used', 'French reports and chat answers use the English word "tokens", not the translation "jetons".\n\n**Why:** he corrected a report.')
mem('glyphs', 'monochrome glyphs only in pages', 'Use monochrome glyphs only, warning sign included, in generated pages.\n\n**Why:** emoji render in colour in VS Code.\n\n**How to apply:** pick from the glyph list.')
mem('progress', 'every script shows progress', 'Every long script prints its progress, one line per step.\n\n**Why:** in shop-web a silent build looked hung.\n\n**How to apply:** print a counter. See [[gone-memory]].')
mem('shop-rooms', 'rooms live in the game', 'In shop-web the rooms live in the game, not in the lobby.')
mem('old-note', 'an old general note about shells', 'Quote every variable in pasted shell lines.', false)
fs.writeFileSync(path.join(ROOT, 'rules/glyphs.md'), '---\nscope: general\n---\nMonochrome glyphs only, the warning sign included, in every generated page ; emoji render in colour in VS Code.\n')
const old = new Date('2026-01-02T00:00:00Z')
fs.utimesSync(path.join(ROOT, 'memory/old-note.md'), old, old)
fs.writeFileSync(path.join(ROOT, 'memory/MEMORY.md'), ['say-tokens', 'tokens-in-french', 'glyphs', 'progress', 'shop-rooms', 'missing-one'].map(n => `- [${n}](${n}.md)`).join('\n') + '\n')

const run = (...a) => spawnSync('node', [SORT, '--root', ROOT, '--out', OUT, '--date', '2026-12-19', ...a], {
	env: { ...process.env, SCOPE_GUARD_ROOT: ROOT, SCOPE_GUARD_WORKSPACE: WS }, encoding: 'utf8' })

let pass = 0, total = 0
const check = (title, ok, detail = '') => { total++; if (ok) pass++; console.log(`${ok ? 'ok  ' : 'FAIL'} ${title}${ok ? '' : `\n       ${detail}`}`) }

const before = fs.readdirSync(path.join(ROOT, 'memory')).map(f => f + fs.readFileSync(path.join(ROOT, 'memory', f), 'utf8')).join('')
const p = run('--print')
const card = JSON.parse(p.stdout)
const by = a => card.batch.filter(b => b.action === a)
check('merge : the reworded duplicate', by('merge').length === 1 && /tokens-in-french|say-tokens/.test(by('merge')[0].from), JSON.stringify(by('merge')))
check('remove : a memory a rule already says (glyphs)', by('remove').some(b => b.file === 'memory/glyphs.md' && b.covered_by === 'rules/glyphs.md'), JSON.stringify(by('remove')))
check('strip : the project only in the « Why: » story', by('strip').some(b => b.file === 'memory/progress.md' && b.hits[0].text === 'shop-web'), JSON.stringify(by('strip')))
check('move : the project in the rule itself → that project', by('move').some(b => b.file === 'memory/shop-rooms.md' && b.to.project === 'shop-web'), JSON.stringify(by('move')))
check('remove : stale (not modified for 180 days, linked by nobody)', by('remove').some(b => b.file === 'memory/old-note.md' && b.stale_days > 300), JSON.stringify(by('remove')))
check('index : a line without its file', by('index-drop').some(b => b.line === 'missing-one.md'))
check('link : a [[link]] to nothing', by('link-drop').some(b => b.link === 'gone-memory'))
check('the card : one question, wait, exactly one rec, a table', card.default === 'wait' && card.options.filter(o => o.rec).length === 1 && card.context.includes('<table>') && card.id === 'sort-2026-12')
const after = fs.readdirSync(path.join(ROOT, 'memory')).map(f => f + fs.readFileSync(path.join(ROOT, 'memory', f), 'utf8')).join('')
check('the volume is untouched', before === after)

const d1 = run('--due', '--min', '1')
const written = fs.existsSync(path.join(OUT, 'cards/sort-2026-12.json'))
check('--due, never sorted : writes the card, one line of additionalContext', written && JSON.parse(d1.stdout).hookSpecificOutput.additionalContext.includes('memory-sort'), d1.stdout + d1.stderr)
const d2 = run('--due', '--min', '1')
check('--due, sorted < 30 days ago : silent', d2.stdout === '', d2.stdout)
fs.rmSync(path.join(OUT, 'cards'), { recursive: true })
const d3 = spawnSync('node', [SORT, '--root', ROOT, '--out', path.join(T, 'no-plans/x/questions'), '--due'], { encoding: 'utf8', env: { ...process.env, SCOPE_GUARD_WORKSPACE: WS } })
check('--due in a core without the plans hub : silent', d3.stdout === '' && d3.status === 0, d3.stdout + d3.stderr)
const ENV_OUT = path.join(T, 'elsewhere/questions')
fs.mkdirSync(path.dirname(ENV_OUT), { recursive: true })
const d4 = spawnSync('node', [SORT, '--root', ROOT, '--date', '2026-12-19', '--due', '--min', '1'], { encoding: 'utf8', env: { ...process.env, SCOPE_GUARD_WORKSPACE: WS, MEMORY_SORT_DIR: ENV_OUT, MEMORY_SORT_PAGE: 'http://x/q/' } })
check('MEMORY_SORT_DIR / MEMORY_SORT_PAGE : the card and its line follow them', fs.existsSync(path.join(ENV_OUT, 'cards/sort-2026-12.json')) && d4.stdout.includes('http://x/q/'), d4.stdout + d4.stderr)

console.log(`\n${pass}/${total} pass`)
fs.rmSync(T, { recursive: true, force: true })
process.exit(pass === total ? 0 : 1)
