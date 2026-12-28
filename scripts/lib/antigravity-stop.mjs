// Runs a Stop hook written for Claude Code in Antigravity, which asks and answers in other words.
//   node antigravity-stop.mjs [--detach] <script.ps1> [arguments]
// Exit code 2 with text on stderr ("go on, this is wrong") becomes {"decision":"continue"}; everything else lets the turn end.
// --detach: starts the script and does not wait for it; the script must not read stdin, nothing is there.
import fs from 'node:fs'
import { spawnSync } from 'node:child_process'

process.env.NoDefaultCurrentDirectoryInExePath = '1'   // else a pwsh.exe lying in the project would be started
const argv = process.argv.slice(2)
const detach = argv[0] === '--detach' && argv.shift()
const pwsh = ['-NoProfile', '-NonInteractive', '-File', ...argv]
let out = {}
try {
  const said = JSON.parse(fs.readFileSync(0, 'utf8').replace(/^\uFEFF/, ''))
  const cwd = [said.cwd, ...(said.workspacePaths ?? [])].find(p => p && fs.existsSync(p)) ?? process.cwd()
  // through Start-Process: a pwsh that Node starts detached has no console and ends without running the script
  if (detach) spawnSync('pwsh', ['-NoProfile', '-NonInteractive', '-Command', `Start-Process pwsh -WindowStyle Hidden -ArgumentList '${pwsh.map(a => /[\s"]/.test(a) ? `"${a}"` : a).join(' ').replace(/'/g, "''")}'`], { cwd, stdio: 'ignore', windowsHide: true })
  else {
    const r = spawnSync('pwsh', pwsh, { cwd, encoding: 'utf8', windowsHide: true, input: JSON.stringify({ hook_event_name: 'Stop', session_id: said.conversationId, cwd, stop_hook_active: said.continuationActive === true }) })
    if (r.status === 2 && r.stderr.trim()) out = { decision: 'continue', reason: r.stderr.trim() }
    else if (r.error || r.status || r.stdout.trim()) process.stderr.write(`${r.error?.message ?? ''}${r.stdout}${r.stderr}`)
  }
} catch (e) { process.stderr.write(`antigravity-stop: ${e.message}`) }
process.stdout.write(JSON.stringify(out))
