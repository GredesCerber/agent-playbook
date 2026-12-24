// Claude Code status line: model · context used · 5h / 7d plan limits · folder · branch
// Claude Code pipes a JSON object to stdin; see https://code.claude.com/docs/en/statusline
const path = require('path');
const fs = require('fs');
const os = require('os');

// The config-backup expansion leaves ~/.agent-playbook/backup-failed when it could not start, and
// <config>/.sync-failed when a run failed; the config folder comes from the playbook pointer. Read once
// per call; any error just hides the warning.
function backupFailed() {
  const notes = path.join(os.homedir(), '.agent-playbook');
  if (fs.existsSync(path.join(notes, 'backup-failed'))) return true;
  try {
    const ptr = JSON.parse(fs.readFileSync(path.join(notes, 'config.json'), 'utf8'));
    return Boolean(ptr.configDir) && fs.existsSync(path.join(ptr.configDir, '.sync-failed'));
  } catch { return false; }
}

let input = '';
process.stdin.on('data', (d) => (input += d)).on('end', () => {
  let j = {};
  try { j = JSON.parse(input); } catch { /* print what we can */ }

  // green below 60%, yellow from 60%, red from 85%
  const color = (pct, text) => {
    const code = pct >= 85 ? 31 : pct >= 60 ? 33 : 32;
    return `\x1b[${code}m${text}\x1b[0m`;
  };
  const pctPart = (label, value) =>
    value == null ? null : color(value, `${label} ${Math.round(value)}%`);

  const dir = j.workspace?.current_dir || j.cwd;
  const parts = [
    j.model?.display_name,
    pctPart('ctx', j.context_window?.used_percentage),
    pctPart('5h', j.rate_limits?.five_hour?.used_percentage),
    pctPart('7d', j.rate_limits?.seven_day?.used_percentage),
    dir && path.basename(dir),
    j.worktree?.branch,
    backupFailed() && '\x1b[31mbackup failed\x1b[0m',
  ].filter(Boolean);

  process.stdout.write(parts.join(' · '));
});
