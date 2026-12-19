#!/usr/bin/env node
// scope: general
// memory-sort — the monthly sort of the general memory (B5, palier 2).
//
// Reads <root>/memory/ (one memory per file + MEMORY.md) and proposes, never
// applies, one batch :
//   - move     : a memory that fails the scope guard (a project name, path or
//                data) → the project's memory, or the workshop's ;
//   - label    : memories without `scope: general` (one grouped row) ;
//   - merge    : two memories that say the same thing (word cosine ≥ --dup) ;
//   - covered  : a memory a rule or a skill of the volume already says (≥ --covered) ;
//   - stale    : not modified for --stale-days, and linked by no other memory ;
//   - index    : MEMORY.md lines without a file, files without a line, [[links]] to nothing.
// Output : ONE card for the questions page (same format as the plans' cards),
// `<out>/cards/sort-<YYYY-MM>.json`, with its table and a `batch` field the
// apply step executes once the user answers « ok » (or « ok » + a note of exceptions).
// Nothing in the volume is touched.
//
//   node memory-sort.mjs [--root <dir>] [--out <questions dir>] [--date YYYY-MM-DD] [--print]
//   node memory-sort.mjs --due     SessionStart : sorts only if the last card is ≥ 30 days old
//                                  and the memory holds ≥ 50 files or a guard failure ;
//                                  prints one line of additionalContext, else nothing.
// Env : MEMORY_SORT_DIR (the questions folder, default /workspace/plans/memory-sort/questions ;
// --due stays silent when its parent folder does not exist), MEMORY_SORT_PAGE (its URL).
// Options : --dup 0.4  --covered 0.25 (calibrated 2026-12-19 : a reworded duplicate scored 0.53, the closest real pair 0.25 ; a memory restated by a skill 0.29)  --stale-days 180  --every-days 30  --min 50

import fs from 'node:fs'
import path from 'node:path'
// Ships beside scope-guard.mjs.
const { checkContent, loadNames, frontMatter } = await import('./scope-guard.mjs')

const args = process.argv.slice(2)
const opt = (name, def) => { const i = args.indexOf(name); return i >= 0 ? args[i + 1] : def }
const ROOT = opt('--root', process.env.SCOPE_GUARD_ROOT || '/opt/claude-general')
const OUT = opt('--out', process.env.MEMORY_SORT_DIR || '/workspace/plans/memory-sort/questions')
const PAGE = opt('--page', process.env.MEMORY_SORT_PAGE || 'http://localhost:25002/memory-sort/questions/')
const TODAY = opt('--date', new Date().toISOString().slice(0, 10))
const DUP = Number(opt('--dup', 0.4))
const COVERED = Number(opt('--covered', 0.25))
const STALE_DAYS = Number(opt('--stale-days', 180))
const EVERY_DAYS = Number(opt('--every-days', 30))
const MIN = Number(opt('--min', 50))

// ---------------------------------------------------------------- reading

const STOP = {}
for (const w of ('the a an and or of to in on for is are be it its this that with as at by from not no never always ' +
	'when what which who how why apply into than then them they their there here has have had was were will would can ' +
	'could should must one two any all each every only also just more most so but if do does did done get gets use ' +
	'used uses via own same other before after over under out up down new kev kev\'s le la les un une des du de et ou ' +
	'en est pas que qui pour dans sur avec ce cette ces il elle on ne se sa son ses au aux').split(' ')) STOP[w] = true

function words(text) {
	const out = {}
	const re = /[a-zà-ÿ][a-zà-ÿ0-9-]{2,}/g
	const low = text.toLowerCase()
	let m
	while ((m = re.exec(low))) {
		const w = m[0].replace(/(ing|ed|es|s)$/, '')
		if (w.length > 2 && !STOP[w]) out[w] = (out[w] || 0) + 1
	}
	return out
}

function body(content) {
	const fm = frontMatter(content)
	let t = fm === null ? content : content.slice(content.indexOf('---', 3) + 3)
	t = t.replace(/\*\*(Why|How to apply)\s*:\*\*/g, ' ')
	const desc = fm && /^description:\s*(.*)$/m.exec(fm)
	return (desc ? desc[1] + '\n' : '') + t
}

function modified(file, content) {
	const fm = frontMatter(content)
	const m = fm && /^\s*modified:\s*["']?([0-9T:.\-+Z]+)/m.exec(fm)
	const t = m ? Date.parse(m[1]) : NaN
	return Number.isNaN(t) ? fs.statSync(file).mtimeMs : t
}

function readDir(dir, pick) {
	const out = []
	let entries = []
	try { entries = fs.readdirSync(dir, { withFileTypes: true, recursive: true }) } catch { return out }
	for (const e of entries) {
		if (!e.isFile() || !pick(e.name)) continue
		const file = path.join(e.parentPath || e.path, e.name)
		out.push({ file, rel: path.relative(ROOT, file).split(path.sep).join('/'), content: fs.readFileSync(file, 'utf8') })
	}
	return out
}

// ---------------------------------------------------------------- similarity

function tfidf(docs) {
	const df = {}
	for (const d of docs) for (const w in d.w) df[w] = (df[w] || 0) + 1
	const n = docs.length
	for (const d of docs) {
		const v = {}
		let norm = 0
		for (const w in d.w) {
			const x = (1 + Math.log(d.w[w])) * Math.log(1 + n / df[w])
			v[w] = x
			norm += x * x
		}
		norm = Math.sqrt(norm) || 1
		for (const w in v) v[w] /= norm
		d.v = v
	}
}

function cosine(a, b) {
	let s = 0
	for (const w in a) if (b[w] !== undefined) s += a[w] * b[w]
	return s
}

// ---------------------------------------------------------------- the sort

const KIND_FR = {
	'project name': 'le projet', 'core name': 'le cœur', 'account name': 'le compte', 'host name': 'la machine',
	'project path': 'le chemin', 'workspace path': 'le chemin', 'home path (user name)': 'le chemin',
	'e-mail': 'l’adresse', 'token / key': 'le secret', 'IP address': 'l’adresse IP', 'private host name': 'la machine',
}

export function sort() {
	const names = loadNames(ROOT)
	const memDir = path.join(ROOT, 'memory')
	const index = fs.existsSync(path.join(memDir, 'MEMORY.md')) ? fs.readFileSync(path.join(memDir, 'MEMORY.md'), 'utf8') : ''
	const mems = readDir(memDir, n => n.endsWith('.md') && n !== 'MEMORY.md')
	const refs = [...readDir(path.join(ROOT, 'rules'), n => n.endsWith('.md')), ...readDir(path.join(ROOT, 'skills'), n => n.endsWith('.md'))]
	const now = Date.parse(TODAY)
	const rows = []
	const batch = []
	const busy = {} // a memory gets one proposal : the first that applies, in this order

	for (const m of mems) {
		m.name = path.basename(m.file, '.md')
		m.w = words(body(m.content))
		m.problems = checkContent(m.rel, m.content, names)
	}
	for (const r of refs) r.w = words(body(r.content))
	tfidf([...mems, ...refs])

	// strip / move — fails the guard on content. Hits only in the « Why: » story
	// (the rule itself is general, its origin named a project) → strip them ;
	// a hit in the description or the rule → the memory belongs elsewhere.
	for (const m of mems) {
		const hits = m.problems.filter(p => p.kind !== 'label')
		if (!hits.length) continue
		const lines = m.content.split('\n')
		const why = lines.findIndex(l => /^\*\*Why\s*:\*\*/.test(l)) + 1
		const how = lines.findIndex(l => /^\*\*How to apply\s*:\*\*/.test(l)) + 1
		const inStory = why > 0 && hits.every(p => p.line >= why && (how === 0 || p.line < how))
		const said = hits.slice(0, 3).map(p => `${KIND_FR[p.kind] || p.kind} « ${p.text} » (l. ${p.line})`).join(', ') + (hits.length > 3 ? `, +${hits.length - 3}` : '')
		if (inStory) {
			rows.push(['Nettoyer', m.name, 'même fichier', `la règle est générale, son histoire cite ${said} : remplacer par « un projet »`])
			batch.push({ action: 'strip', file: m.rel, hits })
		} else {
			// one project named, and nothing of the workshop (paths, hosts) → that project ; else the workshop
			const named = {}
			for (const p of hits) if (/^project/.test(p.kind)) named[p.text.replace(/^(apps|packages|products)\//, '')] = true
			const list = Object.keys(named)
			const project = list.length === 1 && hits.every(p => /^project/.test(p.kind)) ? { text: list[0] } : null
			const to = project ? `mémoire du projet ${project.text}` : 'mémoire de l’atelier'
			rows.push(['Déplacer', m.name, to, `la règle elle-même contient ${said}`])
			batch.push({ action: 'move', file: m.rel, to: project ? { project: project.text } : { workshop: true }, hits })
		}
		busy[m.name] = true
	}
	// merge — duplicates among the rest
	const pairs = []
	for (let i = 0; i < mems.length; i++) for (let j = i + 1; j < mems.length; j++) {
		const a = mems[i], b = mems[j]
		if (busy[a.name] || busy[b.name]) continue
		const s = cosine(a.v, b.v)
		if (s >= DUP) pairs.push([s, a, b])
	}
	pairs.sort((x, y) => y[0] - x[0])
	for (const [s, a, b] of pairs) {
		if (busy[a.name] || busy[b.name]) continue
		const [keep, fold] = a.content.length >= b.content.length ? [a, b] : [b, a]
		rows.push(['Fusionner', `${fold.name} → ${keep.name}`, `${keep.name} (un seul fichier)`, `disent la même chose (similarité ${s.toFixed(2)})`])
		batch.push({ action: 'merge', from: fold.rel, into: keep.rel, score: +s.toFixed(3) })
		busy[a.name] = busy[b.name] = true
	}
	// covered — a rule or a skill already says it
	for (const m of mems) {
		if (busy[m.name]) continue
		let best = null
		for (const r of refs) { const s = cosine(m.v, r.v); if (!best || s > best[0]) best = [s, r] }
		if (best && best[0] >= COVERED) {
			rows.push(['Retirer', m.name, `déjà dans ${best[1].rel}`, `une règle ou un skill le dit déjà (similarité ${best[0].toFixed(2)}) ; la mémoire sert de brouillon`])
			batch.push({ action: 'remove', file: m.rel, covered_by: best[1].rel, score: +best[0].toFixed(3) })
			busy[m.name] = true
		}
	}
	// stale — old and linked by nobody
	for (const m of mems) {
		if (busy[m.name]) continue
		const days = Math.floor((now - modified(m.file, m.content)) / 864e5)
		if (days < STALE_DAYS) continue
		const linked = mems.some(o => o !== m && o.content.includes(`[[${m.name}]]`))
		if (linked) continue
		rows.push(['Retirer', m.name, 'sauvegarde git du volume', `pas modifié depuis ${days} jours, aucun autre souvenir n’y renvoie`])
		batch.push({ action: 'remove', file: m.rel, stale_days: days })
		busy[m.name] = true
	}
	// index — MEMORY.md and [[links]]
	const listed = {}
	const lineRe = /\]\(([^)]+\.md)\)/g
	let lm
	while ((lm = lineRe.exec(index))) listed[lm[1]] = true
	const files = {}
	for (const m of mems) files[path.basename(m.file)] = true
	for (const f in listed) if (!files[f]) {
		rows.push(['Index', f, 'MEMORY.md', 'la ligne pointe vers un fichier absent : retirer la ligne'])
		batch.push({ action: 'index-drop', line: f })
	}
	const unlisted = mems.filter(m => !listed[path.basename(m.file)] && !busy[m.name])
	if (unlisted.length) {
		rows.push(['Index', unlisted.map(m => m.name).join(', '), 'MEMORY.md', `${unlisted.length} fichier(s) sans ligne dans l’index : Claude ne les voit jamais ; ajouter la ligne`])
		batch.push({ action: 'index-add', files: unlisted.map(m => m.rel) })
	}
	for (const m of mems) {
		const re = /\[\[([^\]]+)\]\]/g
		let l
		while ((l = re.exec(m.content))) if (!files[`${l[1]}.md`]) {
			rows.push(['Lien', m.name, `[[${l[1]}]]`, 'renvoie à un souvenir qui n’existe plus : retirer le lien'])
			batch.push({ action: 'link-drop', file: m.rel, link: l[1] })
		}
	}
	// label — grouped
	const unlabelled = mems.filter(m => !busy[m.name] && m.problems.some(p => p.kind === 'label'))
	if (unlabelled.length) {
		rows.push(['Étiqueter', `${unlabelled.length} souvenir(s)`, 'même fichier', 'pas d’étiquette « scope: general » : l’ajouter (le garde-fou refuse sinon toute modification)'])
		batch.push({ action: 'label', files: unlabelled.map(m => m.rel) })
	}
	return { mems: mems.length, rows, batch }
}

// ---------------------------------------------------------------- the card

const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')

export function card({ mems, rows, batch }) {
	const month = TODAY.slice(0, 7)
	const counts = {}
	for (const r of rows) counts[r[0]] = (counts[r[0]] || 0) + 1
	const summary = Object.keys(counts).map(k => `${counts[k]} × ${k.toLowerCase()}`).join(', ')
	const table = '<table><thead><tr><th>#</th><th>Quoi</th><th>Souvenir</th><th>Va où</th><th>Pourquoi</th></tr></thead><tbody>' +
		rows.map((r, i) => `<tr><td>${i + 1}</td><td>${esc(r[0])}</td><td><code>${esc(r[1])}</code></td><td>${esc(r[2])}</td><td>${esc(r[3])}</td></tr>`).join('') +
		'</tbody></table>'
	return {
		v: 1, id: `sort-${month}`, section: 'Tri mensuel de la mémoire générale', order: Number(month.replace('-', '')),
		from: 'Tri mensuel · mémoire générale',
		title: `Tri du ${TODAY} : ${rows.length} changement(s) proposé(s) dans la mémoire générale`,
		context: `<p>La mémoire générale (celle que chargent tous tes cœurs et projets) compte ${mems} souvenirs. ` +
			`Le tri propose : ${summary || 'rien'}. Rien n’est encore fait. « Appliquer » fait tout le tableau d’un coup ; ` +
			'pour une exception, choisis « avec mes changements » et écris les numéros dans la note (« sauf 3 et 7 »). ' +
			'Un souvenir retiré reste dans l’historique git du volume.</p>' + table,
		options: [
			{ id: 'ok', label: 'Appliquer tout le tableau', why: 'Chaque ligne a sa raison ; la sauvegarde git garde tout ce qui sort.', rec: true },
			{ id: 'change', label: 'Appliquer, sauf ce que je note', why: 'Écris dans la note les numéros à garder tels quels, ou ce qui change.' },
			{ id: 'no', label: 'Ne rien appliquer ce mois-ci', why: 'Le tri repassera dans 30 jours.' },
		],
		default: 'wait', applied: 'Rien ne bouge sans ta réponse.',
		batch,
	}
}

// ---------------------------------------------------------------- main

function lastSortDays() {
	let newest = 0
	try {
		for (const f of fs.readdirSync(path.join(OUT, 'cards'))) if (/^sort-\d{4}-\d{2}\.json$/.test(f))
			newest = Math.max(newest, fs.statSync(path.join(OUT, 'cards', f)).mtimeMs)
	} catch {}
	return newest ? (Date.parse(TODAY) - newest) / 864e5 : Infinity
}

const isMain = process.argv[1] && fs.realpathSync(process.argv[1]) === new URL(import.meta.url).pathname
if (isMain) {
	if (args.includes('--due')) {
		process.on('uncaughtException', () => process.exit(0))
		if (!fs.existsSync(path.join(ROOT, 'memory')) || !fs.existsSync(path.dirname(OUT)) || lastSortDays() < EVERY_DAYS) process.exit(0)
		const result = sort()
		const failing = result.batch.some(b => b.action === 'move')
		if ((result.mems < MIN && !failing) || !result.rows.length) process.exit(0)
		const c = card(result)
		fs.mkdirSync(path.join(OUT, 'cards'), { recursive: true })
		fs.writeFileSync(path.join(OUT, 'cards', `${c.id}.json`), JSON.stringify(c, null, 2) + '\n')
		const msg = `Monthly memory sort : ${result.rows.length} change(s) to the general memory wait for the user's one-click answer at ${PAGE} — mention it in one line in your first reply, do nothing else about it.`
		process.stdout.write(JSON.stringify({ hookSpecificOutput: { hookEventName: 'SessionStart', additionalContext: msg } }))
		process.exit(0)
	}
	const c = card(sort())
	if (args.includes('--print')) {
		console.log(JSON.stringify(c, null, 2))
	} else {
		fs.mkdirSync(path.join(OUT, 'cards'), { recursive: true })
		const file = path.join(OUT, 'cards', `${c.id}.json`)
		fs.writeFileSync(file, JSON.stringify(c, null, 2) + '\n')
		console.log(`memory-sort : ${c.batch.length} proposal(s) → ${file}`)
	}
}
