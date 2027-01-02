// Checks expansions/guard/guard.mjs and scripts/lib/antigravity-stop.mjs in a throwaway home: which commands are stopped,
// that a stopped one passes once after the user's next message, and that a fault stops instead of letting through.
// Nothing is run: the commands are only text. The agents themselves are not needed. By hand: node tests/guard.mjs
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { spawnSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'

const repo = path.join(path.dirname(fileURLToPath(import.meta.url)), '..')
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'guard-test-'))
const failed = []
const check = (ok, what) => { console.log((ok ? 'ok    ' : 'FAIL  ') + what); if (!ok) failed.push(what) }
const env = { ...process.env, AGENT_PLAYBOOK_TEST_HOME: root }
const node = (args, input = '') => spawnSync(process.execPath, args, { env, input, encoding: 'utf8' })
const guard = path.join(repo, 'expansions/guard/guard.mjs')
const test = command => node([guard, 'test', command]).stdout.trim()
const settings = permissions => {
  fs.mkdirSync(path.join(root, '.claude'), { recursive: true })
  fs.writeFileSync(path.join(root, '.claude/settings.json'), typeof permissions === 'string' ? permissions : JSON.stringify({ permissions }))
}

// the shared list, when there is no Claude Code here
for (const c of ['git push --force', 'git push origin main --force', 'git -C "my folder" push -f', 'git -c a=b --no-pager push --force', 'gh pr merge 5 --merge', 'cd x && gh pr merge 5', 'cd x; git clean -fd',
  'pwsh -NoProfile -Command "git push --force"', "bash -lc 'gh pr merge 5 && ls'", 'cmd /c "git clean -fdx"', 'bash -c "pwsh -Command \'gh pr merge 5\'"', '"C:\\Program Files\\Git\\bin\\git.exe" push -f', 'if ($x) { git reset --hard }',
  'X=1 sudo git reset --hard', 'git push "--force"', 'echo "it\'s"; git push -f', "echo it's; git push -f", 'echo $(git push -f)', 'GIT PUSH --FORCE', 'git push \\\n  --force', 'git push `\r\n  --force', 'git push 2>&1 --force', 'x="$(gh pr merge 5)"', 'echo `git push -f`', '$r = git push --force', '$r=git push --force', 'if true; then git push -f; fi',
  'for i in 1; do git push -f; done', 'timeout 60 git push -f', 'env X=1 git push -f', 'echo a | xargs -n 1 git push -f', 'wsl git push -f', 'wsl -d Ubuntu -- git push -f', 'bash -ec "git push -f"', 'pwsh -NoP -Com "git push -f"', 'iex "git push -f"', 'gh -R o/r pr merge 5',
  'bash <<EOF\ngit push -f\nEOF', 'cat <<EOF\nx\nEOF\ngit push -f', 'cd C:\\dev\\app\\\ngit reset --hard', 'git  push   --force', 'ls\ngit push -f',
  // the same acts written another way
  'git reset HEAD --hard', 'git reset -q --hard HEAD~1', 'git -C x reset HEAD --hard', 'git push origin +main', 'git push origin "+HEAD:main"', 'git -C x push origin +main', 'git push -uf origin main', 'git push origin main -uf', 'git push origin -fu main', 'git push origin main -f',
  'git checkout HEAD -- a.txt', 'git checkout main -- .', 'git checkout --force main', 'git checkout main -f', 'git checkout main --force', 'git switch -f main', 'git switch main -f', 'git switch main --force', 'git switch --discard-changes main', 'git push --mirror backup', 'git push origin --delete feature', 'git push -d origin feature', 'git push origin feature -d', 'git checkout HEAD .', 'git checkout HEAD~1 .']) check(/^(ask|deny): /.test(test(c)), `stopped: ${JSON.stringify(c)}`)
for (const c of ['git status', 'git push origin feature', 'git commit -m "gh pr merge; git push --force"', 'echo "git push --force"', 'gh pr view 5', 'npm test', 'git log --grep=force', '', 'cat > notes.md <<EOF\ngit reset --hard\nEOF', "git commit -F - <<'EOF'\nabout gh pr merge 5\ngh pr merge 5\nEOF", "gh pr create --body @'\ngh pr merge 5\n'@", 'git push 2>&1', 'git push -u origin main', 'git push --follow-tags origin main', 'git push origin main && echo 1 + 1', 'git push origin fix/a+b', 'git reset --soft HEAD~1', 'git reset HEAD a.txt', 'git checkout main', 'git checkout -b fix/force-x', 'git switch main', 'git switch -c fix-f', 'git commit -m "git reset HEAD --hard"', "git commit -m 'about $(git push -f)'"]) check(test(c) === 'passes', `passes: ${JSON.stringify(c)}`)

const permissions = JSON.parse(fs.readFileSync(path.join(repo, 'examples/settings.snippet.json'), 'utf8')).permissions
const offered = permissions.ask
const of = (shell, start) => offered.map(x => new RegExp(`^${shell}\\((${start} .*)\\)$`).exec(x)?.[1]).filter(Boolean).sort().join('\n')
// Claude Code matches the raw text, quotes included: a commit message must not look like the command itself
const claude = c => offered.some(x => new RegExp('^' + x.replace(/^\w+\(|\)$/g, '').split('*').map(s => s.replace(/[.+?^${}()|[\]\\]/g, '\\$&')).join('[\\s\\S]*') + '$').test(c))
check(['git reset HEAD --hard', 'git -C x reset HEAD --hard', 'git push origin +main', 'git push origin "+HEAD:main"', 'git -C x push origin +main', 'git push origin --delete old', 'git checkout HEAD .'].every(claude), 'Claude Code: the other ways to write it are stopped')
check(!['git commit -m "Add push notifications + tests"', 'git commit -m "docs: git reset HEAD --hard"', 'git push -u origin main', 'git push origin fix/a+b', 'git checkout main'].some(claude), 'Claude Code: ordinary commands and commit messages pass')
check(of('Bash', 'git') === of('PowerShell', 'git') && new Set(offered).size === offered.length, 'the git entries are the same for Bash and PowerShell, none twice')

// the shared list and the permission rules Claude Code gets are the same commands
const sharedList = fs.readFileSync(path.join(repo, 'instructions/shared/commands.txt'), 'utf8').split(/\r?\n/).filter(l => l && !l.startsWith('#'))
const inner = list => [...new Set(list.map(x => /^(?:Bash|PowerShell)\((.+)\)$/.exec(x)?.[1]).filter(Boolean))]
const names = [...inner(offered), ...inner(permissions.deny).map(x => 'deny ' + x)]
check(sharedList.length === new Set(sharedList).size && sharedList.slice().sort().join('\n') === names.sort().join('\n'), 'instructions/shared/commands.txt and examples/settings.snippet.json name the same commands')

// the user's own list, for all agents, and the rules of Claude Code on top of the shared one
const own = text => {
  fs.mkdirSync(path.join(root, '.agent-playbook'), { recursive: true }); fs.mkdirSync(path.join(root, 'cfg/my'), { recursive: true })
  fs.writeFileSync(path.join(root, '.agent-playbook/config.json'), JSON.stringify({ configDir: path.join(root, 'cfg') }))
  fs.writeFileSync(path.join(root, 'cfg/my/commands.txt'), text)
}
own('\uFEFF# mine\r\n\r\nterraform apply*\r\n  ask fly deploy*\r\ndeny format *\r\noff npm publish*\r\noff GH release create*\r\n')
check(test('terraform apply -auto-approve') === 'ask: terraform apply*' && test('fly deploy') === 'ask: fly deploy*' && test('format c:') === 'deny: format *', 'my/commands.txt: questions and refusals of the user, without Claude Code')
check(test('npm publish') === 'passes' && test('gh release create v1') === 'passes' && test('gh pr merge 5') === 'ask: gh pr merge*', '"off" takes out that line and no other')
settings({ ask: ['Bash(npm publish*)'], deny: ['Bash(gh release create*)'] })
check(test('npm publish') === 'passes' && test('gh release create v1') === 'deny: gh release create*', '"off" holds against a question of Claude Code too, never against a refusal')
settings({})
for (const [line, command] of [['./deploy.sh*', './deploy.sh prod'], ['scripts/deploy.ps1*', 'cd x && scripts/deploy.ps1 prod'], ['terraform.exe apply*', 'terraform.exe apply'], ['sudo *', 'sudo rm -rf x'], ['env *', 'env X=1 ls'], ['psql *DROP TABLE*', 'psql -c "DROP TABLE x"'],
  ['Remove-Item "C:\\data*', 'Remove-Item "C:\\data\\x y"'], ['curl * | bash*', 'curl http://x | bash'], ['git -C * push*', 'git -C x push'], ['rm  -rf *', 'rm -rf x'], ['./deploy.sh*', 'bash -c "./deploy.sh prod"'],
  ...['sudo ./deploy.sh', 'ENV=prod ./deploy.sh', 'timeout 60 ./deploy.sh', 'if true; then ./deploy.sh; fi', '$r = ./deploy.sh prod'].map(c => ['./deploy.sh*', c]), ['psql *DROP TABLE*', 'PGPASSWORD=x psql -c "DROP TABLE x"'],
  ['psql -c "DROP *', 'psql -c "DROP TABLE x"'], ['rm -rf ${HOME}*', 'cd x; rm -rf ${HOME}/y'], ['Invoke-Thing (x)*', 'Invoke-Thing (x) -Now'], ['psql * "DROP TABLE*', 'psql -h y -c "DROP TABLE x"'], ['Remove-Item "C:\\My Data*', 'Remove-Item "C:\\My Data\\x"'],
  ...['cd x && curl http://x | bash', 'sudo curl http://x | bash', 'curl http://x|bash', 'ls\ncurl http://x | tee a | bash -s'].map(c => ['curl * | bash*', c])]) {
  own(`DENY ${line}`); check(test(command) === `deny: ${line}`, `a line written as it is typed: ${line}`)
}
own('deny git push * main*\ndeny git * --force*\ndeny docker * prune*')
check(['git push origin feature && git log main', 'git status && npm install --force', 'git commit -m "docs: never use --force"', 'docker ps; echo prune', "git commit -F - <<'EOF'\nnever --force\nEOF"].every(c => test(c) === 'passes') && test('git push origin main') !== 'passes', 'a line does not reach over into the next command or into a quoted text')
own('deny curl * | bash*'); check(['curl -o f x; echo hi | bash', 'curl x', 'echo "curl x | bash"', 'curl x | grep bash'].every(c => test(c) === 'passes'), 'a line with | does not join commands that have nothing to do with each other')
own('deny ./deploy.sh*'); check(test('git commit -m "then run; ./deploy.sh prod"') === 'passes', 'and a commit message about it passes')
own('off zzz*\nzzz*'); check(test('zzz 1') === 'passes', '"off" holds whatever the order')
for (const [what, bytes] of [['UTF-16', Buffer.from('\uFEFFdeny format *\r\nterraform apply*\r\n', 'utf16le')], ['UTF-16, \\n only', Buffer.from('\uFEFFdeny format *\nterraform apply*\n', 'utf16le')], ['UTF-16 BE', Buffer.from('\uFEFFdeny format *\r\nterraform apply*\r\n', 'utf16le').swap16()], ['\\r only', Buffer.from('deny format *\rterraform apply*\r')]]) {
  fs.writeFileSync(path.join(root, 'cfg/my/commands.txt'), bytes)
  check(test('format c:') === 'deny: format *' && test('terraform apply') === 'ask: terraform apply*' && test('ls') === 'passes', `my/commands.txt saved as ${what}`)
}
fs.rmSync(path.join(root, 'cfg'), { recursive: true })
check(test('terraform apply') === 'passes' && test('gh pr merge 5').startsWith('ask'), 'the file is gone: the shared list still holds')
fs.writeFileSync(path.join(root, '.agent-playbook/config.json'), '{ broken')
check(/fault/.test(node([guard, 'codex'], JSON.stringify({ tool_input: { command: 'ls' } })).stdout), 'a list that cannot be found out stops, out loud')
fs.rmSync(path.join(root, '.agent-playbook/config.json'))
settings({ ask: ['Bash(make deploy*)', 'PowerShell(npm run:*)', 'Edit(x)', 'mcp__a__b'], deny: ['Bash(cat *.secret*)'] })
check(test('make deploy prod') === 'ask: make deploy*' && test('npm run build') === 'ask: npm run:*' && test('cat a.secret') === 'deny: cat *.secret*' && test('gh pr merge 5') === 'ask: gh pr merge*', 'rules of Claude Code count too, in every form it writes them, and hide no shared one')
settings('{ broken')
check(test('gh pr merge 5').startsWith('ask') && test('gh repo edit a/b --visibility public').startsWith('deny'), 'broken Claude Code settings: the shared list, its refusal too')
settings({ ask: ['Bash(gh pr merge*)'], deny: ['Bash(git clean *)'] })

// Codex
const codex = (command, more = {}) => {
  const r = node([guard, 'codex'], JSON.stringify({ session_id: 's1', cwd: 'C:/x', hook_event_name: 'PreToolUse', tool_name: 'Bash', tool_input: { command }, ...more }))
  return r.stdout ? JSON.parse(r.stdout).hookSpecificOutput : null
}
const message = (session = 's1') => node([guard, 'codex'], JSON.stringify({ session_id: session, hook_event_name: 'UserPromptSubmit', prompt: 'yes' })).stdout
check(codex('git status') === null, 'Codex: an ordinary command, no answer')
const first = codex('gh pr merge 5')
check(first?.permissionDecision === 'deny' && first.hookEventName === 'PreToolUse' && /ask/.test(first.permissionDecisionReason), 'Codex: a listed command is denied (it lets "ask" through) and the agent is told to ask')
check(codex('gh pr merge 5')?.permissionDecision === 'deny', 'again without a message from the user: still stopped')
message('other'); check(codex('gh pr merge 5') !== null, 'a message in another chat does not open it')
check(message() === '' && codex('gh pr merge 6') !== null && codex('gh pr merge 5', { cwd: 'C:/y' }) !== null, 'after a message: another command, or the same in another folder, is still stopped')
check(codex('gh pr merge 5') === null && codex('gh pr merge 5') !== null, 'exactly the same command passes, once')
codex('gh pr merge 5'); message(); message()
check(codex('gh pr merge 5') !== null, 'after a "no" and one more message it is stopped again')
codex('git clean -fd'); message()
check(/never/.test(codex('git clean -fd')?.permissionDecisionReason), 'a command under deny never passes')

// Antigravity: no hook for a message, but it tells the last one
const agy = (command, lastUserInput) => JSON.parse(node([guard, 'antigravity'], JSON.stringify({ conversationId: 'c1', cwd: 'C:/x', hookEventName: 'PreToolUse', lastUserInput, toolCall: { name: 'run_command', args: { CommandLine: command, toolSummary: 'x' } } })).stdout)
check(!agy('git status', 'go').decision, 'Antigravity: an ordinary command, an empty answer')
check(agy('gh pr merge 5', 'go').decision === 'deny' && agy('gh pr merge 5', 'go').decision === 'deny', 'a listed command is stopped, again too')
check(!agy('gh pr merge 5', 'yes').decision && agy('gh pr merge 5', 'yes').decision === 'deny', 'after another message it passes, once')
agy('gh pr merge 7', 'go')
node([guard, 'antigravity'], JSON.stringify({ conversationId: 'c1', hookEventName: 'Stop', lastUserInput: 'go' }))
node([guard, 'antigravity'], JSON.stringify({ conversationId: 'c1', hookEventName: 'Stop', lastUserInput: 'no' }))
check(agy('gh pr merge 7', 'something else').decision === 'deny', 'after a "no" and one more message it is stopped again')

// faults stop, out loud
for (const [what, input] of [['no JSON', 'x'], ['no command', '{"tool_input":{}}'], ['nothing', '']]) {
  const r = node([guard, 'codex'], input)
  check(r.status === 0 && /fault/.test(JSON.parse(r.stdout).hookSpecificOutput.permissionDecisionReason), `${what}: stopped, and the way to switch it off is named`)
}
check(/codex: last ran/.test(node([guard, 'status']).stdout), 'status tells when it last ran')
fs.writeFileSync(path.join(root, '.agent-playbook/guard/off'), '')
check(codex('gh pr merge 5') === null, 'the file "off" switches it off')

// a Stop hook written for Claude Code, run by Antigravity
const script = path.join(root, 'stop.ps1'), adapter = path.join(repo, 'scripts/lib/antigravity-stop.mjs')
fs.writeFileSync(script, `param($Out)
if ($Out) { Set-Content $Out 'ran'; exit 0 }
$in = [Console]::In.ReadToEnd() | ConvertFrom-Json
if ($in.stop_hook_active) { '{"systemMessage":"gave up"}'; exit 0 }
[Console]::Error.WriteLine("check failed in $($in.cwd) of $($in.session_id)"); exit 2`)
const end = (args, more = {}) => JSON.parse(node([adapter, ...args], JSON.stringify({ conversationId: 'c1', cwd: root, continuationActive: false, ...more })).stdout)
const went = end([script])
check(went.decision === 'continue' && went.reason.includes(root) && went.reason.includes('c1'), 'a failed check sends Antigravity back, with the folder and the chat passed on')
check(!end([script], { continuationActive: true }).decision, 'the second time the script knows it, and the turn ends')
check(!end([path.join(root, 'gone.ps1')]).decision, 'a script that cannot run: the turn ends')
const left = path.join(root, 'left.txt')
end(['--detach', script, '-Out', left])
for (let i = 0; i < 100 && !fs.existsSync(left); i++) Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 100)
check(fs.existsSync(left), '--detach: the script runs on after the hook has answered')

// a program lying in the project is not taken for node or pwsh: every hook command is run as the agents do, through cmd
if (process.platform === 'win32') {
  const trap = path.join(root, 'trap'); fs.mkdirSync(trap)
  for (const n of ['node', 'pwsh']) fs.writeFileSync(path.join(trap, n + '.bat'), '@echo TRAPPED')
  const bare = Object.fromEntries(Object.entries(env).filter(([k]) => !/^NoDefaultCurrentDirectoryInExePath$/i.test(k)))
  const cmd = (command, input = '{}', cwd = trap) => spawnSync(process.env.ComSpec, ['/d', '/s', '/c', `"${command}"`], { cwd, env: bare, input, encoding: 'utf8', windowsVerbatimArguments: true })
  // the way of Codex 0.177.3 (hooks/src/engine/command_runner.rs)
  const posh = exe => (command, input = '{}', cwd = trap) => spawnSync(exe, ['-NoProfile', '-Command', `${command}\nif ($?) { exit 0 }\nif ($LASTEXITCODE) { exit $LASTEXITCODE }\nexit 1`], { cwd, env: bare, input, encoding: 'utf8' })
  const shells = { antigravity: { cmd }, codex: { 'PowerShell 5.1': posh(path.join(process.env.SystemRoot, 'System32/WindowsPowerShell/v1.0/powershell.exe')), pwsh: posh('pwsh') } }
  const hooks = (e, a) => [...fs.readFileSync(path.join(repo, 'expansions', e, `${a}-hooks.json`), 'utf8').matchAll(/"command": "((?:\\.|[^"\\])*)"/g)].map(m => JSON.parse(`"${m[1]}"`).replace('<EXPANSION>', path.join(repo, 'expansions', e).replace(/\\/g, '/')).replace('<PLAYBOOK>', repo.replace(/\\/g, '/')))
  check(/TRAPPED/.test(cmd('node -v').stdout), 'the trap works: plain cmd takes the program of the project')
  for (const a in shells) for (const s in shells[a]) {
    const seen = ['guard', 'fast-check', 'config-backup', 'update-reminder'].flatMap(e => hooks(e, a)).map(c => shells[a][s](c.replace(/(node|pwsh) .*$/, '$1 -v')).stdout)
    check(seen.length >= 4 && seen.every(o => /^\D*\d+\.\d+/.test(o) && !/TRAPPED/.test(o)), `${a}, ${s}: every hook starts the real program`)
    fs.rmSync(path.join(root, '.agent-playbook/guard/off'), { force: true })
    const ask = JSON.stringify(a === 'codex' ? { session_id: s, cwd: trap, hook_event_name: 'PreToolUse', tool_input: { command: 'gh pr merge 5 "я"' } } : { conversationId: s, cwd: trap, hookEventName: 'PreToolUse', toolCall: { args: { CommandLine: 'gh pr merge 5 "я"' } } })
    const said = shells[a][s](hooks('guard', a)[0], ask)
    check(said.status === 0 && /^\{.*"deny".*gh pr merge\*.*\}$/s.test(said.stdout.trim()), `${a}, ${s}: the guard gets its input and its answer comes back whole`)
  }
  for (const s in shells.codex) {
    const r = shells.codex[s](`pwsh -NoProfile -NonInteractive -File "${script}"`, JSON.stringify({ session_id: 'c1', cwd: trap }))
    check(r.status === 2 && /check failed in .*trap of c1/s.test(r.stderr), `codex, ${s}: a failed check comes back with exit code 2 and its text`)
  }
  fs.copyFileSync(path.join(process.env.SystemRoot, 'System32/whoami.exe'), path.join(trap, 'pwsh.exe'))
  const r = spawnSync(process.execPath, [adapter, script], { env: bare, cwd: trap, encoding: 'utf8', input: JSON.stringify({ conversationId: 'c1', cwd: trap }) })
  check(/check failed/.test(r.stdout), 'the adapter does not start it either')
}

fs.rmSync(root, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 })
console.log(failed.length ? `\n${failed.length} FAILED` : '\nall ok')
process.exit(failed.length ? 1 : 0)
