// Stops dangerous commands before they run, in Codex and Antigravity (Claude Code has rules of its own for that).
// One list for all agents: instructions/shared/commands.txt here, the user's my/commands.txt in their config folder
// (a line is a command to ask about; "deny <command>" is never run; "off <command>" is not asked about), and the
// Bash(...) and PowerShell(...) rules of ~/.claude/settings.json for those who have them.
//   node guard.mjs codex | antigravity     a hook: the agent sends JSON on stdin
//   node guard.mjs test "<command>"        what it would say about a command
//   node guard.mjs status                  when it last ran in each agent
// It guards against the mistakes of an eager agent and is no wall: a command inside a script file or an encoded one is
// not seen. A file named "off" in ~/.agent-playbook/guard switches it off. In Node, not PowerShell: it runs before
// every command, and pwsh takes half a second to start.
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { createHash } from 'node:crypto'
import { fileURLToPath } from 'node:url'

const home = process.env.AGENT_PLAYBOOK_TEST_HOME || os.homedir()   // tests only
const dir = path.join(home, '.agent-playbook', 'guard')
const shared = path.join(path.dirname(fileURLToPath(import.meta.url)), '../../instructions/shared/commands.txt')
const [agent, text] = process.argv.slice(2)

// Notepad and the old PowerShell may write UTF-16
function read(file) {
  const b = fs.readFileSync(file)
  return (b[0] === 0xff && b[1] === 0xfe ? b.toString('utf16le') : b[0] === 0xfe && b[1] === 0xff ? b.subarray(0, b.length & ~1).swap16().toString('utf16le') : b.toString('utf8')).replace(/^\uFEFF/, '')
}
// A file that is not there holds nothing; one that cannot be read is a fault, and a fault stops (see below).
const orNone = get => { try { return get() } catch (e) { if (e.code === 'ENOENT') return []; throw e } }
const lines = file => read(file).split(/\r\n|\r|\n/).map(l => l.trim()).filter(l => l && !l.startsWith('#'))
  .map(l => { const [, kind = 'ask', name] = /^(?:(ask|deny|off)\s+)?([\s\S]+)$/i.exec(l); return { kind: kind.toLowerCase(), name } })
function claude() {
  try {
    const p = JSON.parse(read(path.join(home, '.claude/settings.json'))).permissions ?? {}
    return ['deny', 'ask'].flatMap(kind => (p[kind] ?? []).map(x => /^(?:Bash|PowerShell)\(([\s\S]+)\)$/.exec(x)?.[1]).filter(Boolean).map(name => ({ kind, name })))
  } catch { return [] }   // no Claude Code here, or a broken file: the two lists are enough
}
function list() {
  const own = orNone(() => lines(path.join(JSON.parse(read(path.join(home, '.agent-playbook/config.json'))).configDir, 'my/commands.txt')).map(p => ({ ...p, own: true })))
  const off = new Set(own.filter(p => p.kind === 'off').map(p => p.name.toLowerCase()))
  const all = [...own, ...claude(), ...lines(shared)].filter(p => p.kind === 'deny' || (p.kind === 'ask' && !off.has(p.name.toLowerCase())))
  return [...new Map(all.reverse().map(p => [`${p.kind} ${p.name}`, p])).values()].sort((a, b) => (a.kind === 'ask') - (b.kind === 'ask'))
    .map(p => ({ ...p, re: new RegExp('^' + p.name.replace(/:\*$/, '*').replace(/\s+/g, ' ').split('*').map(s => s.replace(/[.+?^${}()|[\]\\]/g, '\\$&')).join('[\\s\\S]*').replace(/ \[\\s\\S\]\*$/, '(?: [\\s\\S]*)?') + '$', 'i') }))
}

const SHELL = /^(?:pwsh|powershell|bash|sh|zsh|cmd)$/i
// Text that is data and not a command: the body of a heredoc (unless a shell reads it) and of a PowerShell here-string.
// Lines joined with \ or ` become one, "2>&1" does not cut a command in two.
function plain(line) {
  return line
    .replace(/@(['"])\r?\n[\s\S]*?\n\1@/g, '_')
    .replace(/^(.*)<<-?[ \t]*(['"]?)(\w+)\2(.*)\r?\n([\s\S]*?\n)??[ \t]*\3[ \t]*\r?$/gm, (all, before, q, word, after, body) =>
      `${before} ${after}\n${/(?:^|[|&;\s])(?:pwsh|powershell|bash|sh|zsh)(?:\.exe)?(?:\s|$)/i.test(before + after) ? body ?? '' : ''}`)
    .replace(/(?<=\s)[\\`]\r?\n/g, ' ')   // not after "cd C:\\folder\\"
    .replace(/\d?>&\d?|&>/g, ' ')
}
// Cut at ; & | ( ) { } and line ends, but not inside quotes. An odd quote: cut everywhere.
function split(line) {
  const out = ['']
  let quote = ''
  for (const c of line) {
    if (quote) { if (c === quote) quote = '' } else if (c === '"' || c === "'") quote = c
    else if (';&|(){}\n\r'.includes(c)) { out.push(''); continue }
    out[out.length - 1] += c
  }
  return quote ? line.split(/[;&|(){}\n\r]+/) : out
}
// what may stand before the command itself: X=1, $r =, sudo, timeout 60, then, ...
const BEFORE = /^(?:\$[\w:.]+\s*\+?=\s*(?=\S)|\w+=(?:"[^"]*"|'[^']*'|[^\s"']*)\s+|(?:sudo|time|command|exec|nohup|rtk|env|then|do|else|if|elif|while|until|try|return|!)\s+|timeout\s+(?:-\S+\s+)*\S+\s+|xargs\s+(?:-\S+\s+(?:\d+\s+)?)*|wsl(?:\.exe)?\s+(?:(?:-d|-u|--cd)\s+\S+\s+|-e\s+|--\s+|--exec\s+)*(?!-))/i
// a quoted text is one argument: a commit message about a push is not a push
const unquote = s => s.replace(/"[^"]*"|'[^']*'/g, q => q.replace(/\s/g, '_')).replace(/["']/g, '').replace(/\s+/g, ' ').trim()
// The user writes a line as they type the command: with a folder, .exe or sudo. So their lines are also compared with each
// command as it came (asTyped), the others only with what is left without all that.
let asTyped = []
function typedRe(name) {
  // a line with | ; or & in it reaches over several commands, but only over the signs it names itself
  const any = SIGN.test(name) ? `[^${[';', '&'].filter(c => !name.includes(c)).join('')}\\n]*` : '[\\s\\S]*'
  const quoted = /["']/.test(name)   // the words inside a quoted text stand with _ between them: psql -c "DROP *, psql *DROP TABLE*
  const text = (SIGN.test(name) ? signs : unquote)(name.replace(/:\*$/, '*')).split('*').map((s, i) => s.replace(/[.+?^${}()|[\]\\]/g, '\\$&').replace(/ /g, (c, at) => quoted || (i && at && !s.startsWith(' ')) ? '[ _]' : ' '))
  let re = text.join('*')
  re = re.replace(/( |\[ _\])\*$/, '(?:$1*)?').replace(/\*/g, () => any)
  return new RegExp('^' + re + '$', 'i')
}
const SIGN = /[|;&(){}]/
const signs = s => unquote(s).replace(/\s*(\|\|?|&&?|;)\s*/g, ' $1 ').trim()
// the whole line, and what is left of it after each sign: "cd x && curl y | bash" also begins with curl
function tails(line) {
  const all = signs(plain(line).replace(/\r?\n/g, ' ; ')), out = []
  for (let s of [all, ...[...all.matchAll(/[|;&(){}]+ ?/g)].map(m => all.slice(m.index + m[0].length))]) for (let was = ''; was !== s;) { out.push(s); was = s; s = s.replace(BEFORE, '') }
  return out
}
function commands(line, depth = 0) {
  const nested = depth < 3 ? [...line.replace(/'[^']*'/g, '_').matchAll(/\$\(([^()]*)\)|(?<!\\)`([^`\n]+)`/g)].flatMap(m => commands(m[1] ?? m[2], depth + 1)) : []
  return nested.concat(split(line).flatMap(part => {
    let s = part.trim()
    for (let was = ''; was !== s;) { asTyped.push(unquote(s)); was = s; s = s.replace(BEFORE, '') }
    const first = /^(?:"([^"]+)"|'([^']+)'|(\S+))/.exec(s)
    if (!first) return []
    const name = (first[1] ?? first[2] ?? first[3]).replace(/^.*[\\/]/, '').replace(/\.(?:exe|cmd)$/i, '')
    let rest = s.slice(first[0].length)
    // options before the real command: git -C folder push = git push, gh -R owner/repo pr = gh pr
    if (/^git$/i.test(name)) rest = rest.replace(/^(?:\s+(?:(?:-C|-c|--git-dir|--work-tree)(?:\s+|=)(?:"[^"]*"|'[^']*'|\S+)|--no-pager|-P))+/, '')
    if (/^gh$/i.test(name)) rest = rest.replace(/^(?:\s+(?:-R|--repo)(?:\s+|=)\S+)+/, '')
    const inner = depth < 3 && (SHELL.test(name) ? /\s(?:-[a-z]*c|-co\w*|\/c|\/k)\s+([\s\S]+)$/i : /^(?:iex|invoke-expression|eval)$/i.test(name) ? /\s+([\s\S]+)$/ : /(?!)/).exec(rest)
    const own = unquote(name + rest)
    return inner ? [own, ...commands(inner[1].trim().replace(/^(["'])([\s\S]*)\1$/, '$2').replace(/\\"/g, '"'), depth + 1)] : [own]
  }))
}
function judge(line) {
  asTyped = []
  const all = commands(plain(line))
  const typed = p => { const re = typedRe(p.name); return (SIGN.test(p.name) ? tails(line) : asTyped).some(c => re.test(c)) }
  return list().find(p => all.some(c => p.re.test(c)) || (p.own && typed(p)))
}

const mark = (session, ...what) => path.join(dir, [session, what.join('\0')].map(x => createHash('sha256').update(String(x)).digest('hex').slice(0, 16)).join('-'))
// Always "deny": on "ask" Codex lets the command through, and so does Antigravity when it runs without a window (agy -p, 1.6.4).
let said = false
function stop(reason) {
  said = true
  const out = agent === 'codex'
    ? { hookSpecificOutput: { hookEventName: 'PreToolUse', permissionDecision: 'deny', permissionDecisionReason: reason } }
    : { decision: 'deny', reason }
  process.stdout.write(JSON.stringify(out))
}

function hook() {
  if (fs.existsSync(path.join(dir, 'off'))) return
  fs.mkdirSync(dir, { recursive: true })
  fs.writeFileSync(path.join(dir, `last-${agent}`), new Date().toISOString())
  const input = JSON.parse(fs.readFileSync(0, 'utf8').replace(/^\uFEFF/, ''))
  const session = input.session_id ?? input.conversationId

  // A command waits as <chat>-<command>.asked. It may run during the answer to the user's very next message and not later:
  // a "no" must not come back as a yes an hour after. Codex tells of a new message; Antigravity only names the last one.
  const words = createHash('sha256').update(String(input.lastUserInput ?? '')).digest('hex')
  const mine = path.basename(mark(session, '')).split('-')[0] + '-'
  const waiting = () => fs.readdirSync(dir).filter(f => f.startsWith(mine)).map(f => path.join(dir, f))
  if (input.hook_event_name === 'UserPromptSubmit') {
    for (const f of waiting().filter(f => f.endsWith('.open'))) fs.rmSync(f, { force: true })
    for (const f of waiting().filter(f => f.endsWith('.asked'))) fs.renameSync(f, f.replace(/asked$/, 'open'))
    return
  }
  if (input.hookEventName === 'Stop') {   // Antigravity: the turn after the question is over
    for (const f of waiting()) if (fs.readFileSync(f, 'utf8') !== words) fs.rmSync(f, { force: true })
    return
  }

  const args = input.tool_input ?? input.toolCall?.args ?? {}
  const line = Object.entries(args).filter(([k]) => /command|^cmd$/i.test(k)).map(([, v]) => Array.isArray(v) ? v.join(' ') : v).filter(v => typeof v === 'string').join('\n')
  if (!line.trim()) throw new Error('no command in what the agent sent')
  const hit = judge(line)
  if (!hit) return
  if (hit.kind === 'deny') return stop(`Blocked: "${hit.name}" is on the user's list of commands an agent never runs. Do not look for another way to do it. Tell the user.`)
  for (const f of fs.readdirSync(dir)) if (/^[0-9a-f]{16}-/.test(f) && Date.now() - fs.statSync(path.join(dir, f)).mtimeMs > 86400e3) fs.rmSync(path.join(dir, f), { force: true })   // a day old: ask again
  const file = mark(session, input.cwd, line)
  if (fs.existsSync(file + '.open')) return fs.rmSync(file + '.open')
  if (agent === 'antigravity' && fs.existsSync(file + '.asked') && fs.readFileSync(file + '.asked', 'utf8') !== words) return fs.rmSync(file + '.asked')
  fs.writeFileSync(file + '.asked', words)
  stop(`Stopped: "${hit.name}" is on the user's list of commands that need their yes. Do not look for another way to do it. ` +
    'Tell the user what this command does and to what, ask, and end your turn. Only if they say yes, run exactly the same command again: after their message it passes once.')
}

if (agent === 'test') {
  const hit = judge(text ?? '')
  console.log(hit ? `${hit.kind}: ${hit.name}` : 'passes')
} else if (agent === 'status') {
  for (const a of ['codex', 'antigravity']) {
    const f = path.join(dir, `last-${a}`)
    console.log(`${a}: ${fs.existsSync(f) ? 'last ran ' + fs.readFileSync(f, 'utf8') : 'has never run'}`)
  }
  if (fs.existsSync(path.join(dir, 'off'))) console.log('switched off by the file "off"')
} else {
  // a crash would let the command through in both agents, so a fault is said out loud and stops
  try { hook() } catch (e) { stop(`The guard hook has a fault (${e.message}), so no command runs. Tell the user: an empty file ${path.join(dir, 'off')} switches the guard off until it is repaired.`) }
  if (!said && agent === 'antigravity') process.stdout.write('{}')   // it wants JSON every time
}
