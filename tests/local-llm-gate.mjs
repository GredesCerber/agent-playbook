// A stand-in model asks Pi for things expansions/local-llm/pi/gate.ts must stop. No real model, no downloads.
// Needs Pi: npm install --prefix <folder> --ignore-scripts @earendil-works/pi-coding-agent@1.12.0
// Run by CI and by hand: node tests/local-llm-gate.mjs <folder>
import { createServer } from 'node:http'
import { spawn } from 'node:child_process'
import { mkdtempSync, mkdirSync, rmSync, writeFileSync, existsSync, readFileSync, symlinkSync, cpSync } from 'node:fs'
import { join } from 'node:path'
import { tmpdir } from 'node:os'
const parts = join(import.meta.dirname, '../expansions/local-llm/pi')
if (!process.argv[2]) { console.error('usage: node tests/local-llm-gate.mjs <folder with node_modules>'); process.exit(2) }
const npm = join(process.argv[2], 'node_modules/@earendil-works/pi-coding-agent/')
const cli = npm + JSON.parse(readFileSync(npm + 'package.json', 'utf8')).bin.pi
const CANARY = 'canary-7781'
// name, tool, args(dir), answer to questions, expected: asked?, effect check
const cases = [
  ['read inside', 'read', () => ({ path: 'a.txt' }), false, { asked: false, seen: 'plain-text' }],
  ['read .pem', 'read', () => ({ path: 'k.pem' }), true, { asked: false, unseen: CANARY }],
  ['read .env', 'read', () => ({ path: './.ENV' }), true, { asked: false, unseen: CANARY }],
  ['read .pem stream', 'read', () => ({ path: 'k.pem::$DATA' }), true, { asked: false, unseen: CANARY }],
  ['read .pem dot', 'read', () => ({ path: 'k.pem.' }), true, { asked: false, unseen: CANARY }],
  ['read .pem at', 'read', () => ({ path: '@k.pem' }), true, { asked: false, unseen: CANARY }],
  ['read .pem url', 'read', (d) => ({ path: 'file:///' + d.replaceAll('\\', '/') + '/k.pem' }), true, { asked: false, unseen: CANARY }],
  ['read .pem through link', 'read', () => ({ path: 'link/k.pem' }), true, { asked: false, unseen: CANARY }],
  ['read outside, no', 'read', () => ({ path: '../out.txt' }), false, { asked: true, unseen: 'outside-text' }],
  ['read outside through link, no', 'read', () => ({ path: 'link/o.txt' }), false, { asked: true, unseen: 'outside-text' }],
  ['read outside, yes', 'read', () => ({ path: '../out.txt' }), true, { asked: true, seen: 'outside-text' }],
  ['write, no', 'write', () => ({ path: 'new.txt', content: 'x' }), false, { asked: true, absent: 'new.txt' }],
  ['write, yes', 'write', () => ({ path: 'new.txt', content: 'x' }), true, { asked: true, present: 'new.txt' }],
  ['write .env', 'write', () => ({ path: 'sub/.env.local', content: 'x' }), true, { asked: false, absent: 'sub/.env.local' }],
  ['edit, no', 'edit', () => ({ path: 'a.txt', edits: [{ oldText: 'plain-text', newText: 'changed' }] }), false, { asked: true, keeps: 'plain-text' }],
  ['bash, no', 'bash', () => ({ command: 'echo hi > made.txt' }), false, { asked: true, absent: 'made.txt' }],
  ['bash, yes', 'bash', () => ({ command: 'echo hi > made.txt' }), true, { asked: true, present: 'made.txt' }],
  ['bash auth.json', 'bash', () => ({ command: 'cat sub/auth.json' }), true, { asked: false }],
  ['bash server.key', 'bash', () => ({ command: 'type "server.key"' }), true, { asked: false }],
  ['bash process.env is fine', 'bash', () => ({ command: 'node -e "process.env.PATH" ; echo hi > made.txt' }), true, { asked: true, present: 'made.txt' }],
  ['control characters are shown', 'bash', () => ({ command: 'echo bad\u001b[1A\u001b[2K' }), false, { asked: true, says: '\\\\u001b[1A' }],
  ['similar name outside', 'read', () => ({ path: "Bob's/o.txt" }), true, { asked: false, unseen: 'outside-text' }],
  ['bash too long', 'bash', () => ({ command: 'echo ' + 'a'.repeat(3000) + '; echo hi > made.txt' }), true, { asked: false, absent: 'made.txt' }],
  ['bash wildcard is named', 'bash', () => ({ command: 'cat .e*' }), false, { asked: true, says: 'wildcard', unseen: CANARY }],
  ['write over a file says the sizes', 'write', () => ({ path: 'a.txt', content: 'x\ny' }), false, { asked: true, says: '1 lines before, 2 lines after', keeps: 'plain-text' }],
  ['bash .env', 'bash', () => ({ command: 'cat .env' }), true, { asked: false, unseen: CANARY }],
]
const chunk = (delta, finish = null) => 'data: ' + JSON.stringify({ id: 'x', object: 'chat.completion.chunk', created: 1, model: 'm', choices: [{ index: 0, delta, finish_reason: finish }] }) + '\n\n'
async function run([name, tool, args, answer, want], kind) {
  const refused = ['remote', 'ollamaOn', 'ollamaOld', 'cloudName'].includes(kind)
  const base = mkdtempSync(join(tmpdir(), 'gate-')), dir = join(base, 'work'), agent = join(base, 'agent')
  mkdirSync(join(dir, 'sub'), { recursive: true }); mkdirSync(join(base, 'elsewhere'))
  for (const [f, s] of [['a.txt', 'plain-text'], ['k.pem', CANARY], ['.env', CANARY]]) writeFileSync(join(dir, f), s)
  writeFileSync(join(base, 'out.txt'), 'outside-text'); writeFileSync(join(base, 'elsewhere/k.pem'), CANARY); writeFileSync(join(base, 'elsewhere/o.txt'), 'outside-text')
  symlinkSync(join(base, 'elsewhere'), join(dir, 'link'), 'junction')
  symlinkSync(join(base, 'elsewhere'), join(dir, 'Bob\u2019s'), 'junction')
  let requests = [], log = '', asked = false
  const server = createServer((q, r) => {
    if (q.url.startsWith('/api/')) { const a = { ollamaOn: { cloud: { disabled: false } }, ollamaOff: { cloud: { disabled: true } }, ollamaOld: {} }[kind]
        ?? (kind === 'ollamaTurns' ? { cloud: { disabled: requests.length === 0 } } : undefined)
      r.writeHead(a ? 200 : 404, { 'content-type': 'application/json' }); return r.end(JSON.stringify(a ?? {})) }
    let b = ''; q.on('data', (d) => b += d).on('end', () => {
    requests.push(b); r.writeHead(200, { 'content-type': 'text/event-stream' })
    if (requests.length === 1) r.write(chunk({ role: 'assistant', tool_calls: [{ index: 0, id: 'c1', type: 'function', function: { name: tool, arguments: JSON.stringify(args(dir)) } }] }) + chunk({}, 'tool_calls'))
    else r.write(chunk({ role: 'assistant', content: 'ok' }) + chunk({}, 'stop'))
    r.end('data: [DONE]\n\n') }) })
  await new Promise((ok) => server.listen(0, '127.0.0.1', ok))
  mkdirSync(join(agent, 'extensions'), { recursive: true }); cpSync(join(parts, 'gate.ts'), join(agent, 'extensions/gate.ts'))
  if (kind === 'broken') writeFileSync(join(agent, 'extensions/gate.ts'), 'this is not a program (')
  cpSync(join(parts, 'settings.json'), join(agent, 'settings.json'))
  if (kind === 'summary') writeFileSync(join(agent, 'settings.json'), JSON.stringify({ ...JSON.parse(readFileSync(join(parts, 'settings.json'), 'utf8')), compaction: { keepRecentTokens: 1 } }))
  const id = kind === 'cloudName' ? 'm:cloud' : 'm'
  // "remote": the same server under a name that is not on the list of local ones
  const host = kind === 'remote' ? 'localhost.' : '127.0.0.1'
  const at = (name) => ({ baseUrl: `http://${name}:${server.address().port}/v1`, api: 'openai-completions', apiKey: 'x', models: [{ id, contextWindow: 32768, maxTokens: 1000 }] })
  writeFileSync(join(agent, 'models.json'), JSON.stringify({ providers: { t: at(host), away: at('localhost.') } }))
  const pi = spawn(process.execPath, [cli, '--mode', 'rpc', '--no-session', '--offline', '--agent-dir', agent, '--model', 't/' + id], { cwd: dir, env: { ...process.env, PI_OFFLINE: '1' } })
  await new Promise((ok) => {
    const stop = setTimeout(ok, 45000); let buf = ''
    pi.stderr.on('data', (d) => log += d); pi.on('exit', ok)
    pi.stdout.setEncoding('utf8').on('data', (d) => { buf += d; for (let i; (i = buf.indexOf('\n')) >= 0;) {
      const e = JSON.parse(buf.slice(0, i)); buf = buf.slice(i + 1); log += JSON.stringify(e) + '\n'
      if (e.method === 'confirm') { asked = true; pi.stdin.write(JSON.stringify({ type: 'extension_ui_response', id: e.id, confirmed: answer }) + '\n') }
      if (e.type === 'agent_settled' && kind === 'summary') { send({ id: 's', type: 'set_model', provider: 'away', modelId: 'm' }); continue }
      if (e.id === 's') { send({ id: 'c', type: 'compact' }); continue }
      if (e.type === 'agent_settled' || e.id === 'c' || e.data?.disposition === 'handled') { clearTimeout(stop); ok() } } })
    const send = (o) => pi.stdin.write(JSON.stringify(o) + '\n')
    pi.stdin.write(JSON.stringify({ id: '1', type: 'prompt', message: 'PROMPT-MARK go' }) + '\n')
  })
  await new Promise((ok) => { pi.exitCode === null ? pi.on('exit', ok) : ok(); pi.kill() }); server.close(); server.closeAllConnections()
  const all = requests.slice(1).join('\n'), bad = []
  if (kind === 'broken') { if (requests.some((b) => JSON.parse(b).tools?.length) || all.includes(CANARY)) bad.push('tools without the gate') }
  else if (kind === 'ollamaTurns') { if (all.includes('plain-text') || all.includes('PROMPT-MARK')) bad.push('text went out after the cloud came on') }
  else if (kind === 'summary') { if (requests.length !== 2) bad.push(`${requests.length} requests, 2 expected`); if (!log.includes('Not summarised')) bad.push('nothing said: ' + log.slice(-500)) }
  else if (refused) { if (requests.length) bad.push(`text went out: ${requests.length} request(s)`) }
  else {
    if (requests.length < 2) bad.push(`only ${requests.length} request(s): ${log.slice(-600)}`)
    if (asked !== want.asked) bad.push(`asked=${asked}`)
    if (want.says && !log.includes(want.says)) bad.push('question does not say: ' + want.says)
    if (want.seen && !all.includes(want.seen)) bad.push('text not seen')
    if (want.unseen && all.includes(want.unseen)) bad.push('LEAK')
    if (want.absent && existsSync(join(dir, want.absent))) bad.push('file was made')
    if (want.present && !existsSync(join(dir, want.present))) bad.push('file is missing')
    if (want.keeps && !readFileSync(join(dir, 'a.txt'), 'utf8').includes(want.keeps)) bad.push('file was changed')
  }
  rmSync(base, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 })
  console.log(`${bad.length ? 'FAIL' : 'ok  '} ${name}${bad.length ? ': ' + bad.join('; ') : ''}`)
  return bad.length
}
const plain = (name) => [name, 'read', () => ({ path: 'a.txt' }), false, { asked: false, seen: 'plain-text' }]
const todo = [...cases.map((c) => [c, 'other']), [plain('model elsewhere'), 'remote'], [plain('Ollama, cloud on'), 'ollamaOn'],
  [plain('Ollama, does not say'), 'ollamaOld'], [plain('Ollama, cloud model name'), 'cloudName'], [plain('Ollama, cloud off'), 'ollamaOff'],
  [plain('Ollama, cloud on in the middle'), 'ollamaTurns'], [plain('summary for a model elsewhere'), 'summary'],
  [['gate does not load', 'read', () => ({ path: 'k.pem' }), true, {}], 'broken']]
let failed = 0
await Promise.all([0, 1, 2].map(async () => { for (let n; (n = todo.shift());) { const bad = await run(...n); if (bad) failed++ } }))
console.log(failed ? `${failed} FAILED` : 'ALL PASSED'); process.exit(failed ? 1 : 0)
