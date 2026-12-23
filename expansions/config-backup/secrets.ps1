# What the backup treats as a secret. Dot-source it, then Test-SecretLine tells whether a line holds one.
# Every pattern is in its own group, so (?i) counts only inside it. A match that is visibly a placeholder
# (xxxxxxxx, ****, your_..., changeme, ...EXAMPLE) is ignored; another match on the same line still counts.
# In a connection string only the password (group "v") is judged, so a user or server name like
# your_db does not hide a real password.
$secretPatterns = @(
    # git hosts
    'gh[pousr]_[A-Za-z0-9]{20,}'
    'github_pat_[A-Za-z0-9_]{20,}'
    'glpat-[A-Za-z0-9_-]{20,}'
    # AI providers
    '(?<![A-Za-z0-9_-])sk-ant-[A-Za-z0-9_-]{10,}'
    '(?<![A-Za-z0-9_-])sk-(proj|svcacct|admin)-[A-Za-z0-9_-]{20,}'
    '(?<![A-Za-z0-9_-])sk-or-v1-[a-f0-9]{40,}'
    '(?<![A-Za-z0-9_-])sk-[A-Za-z0-9]{32,}'
    'AIza[0-9A-Za-z_-]{35}'
    '(?<![A-Za-z0-9])hf_[A-Za-z0-9]{34,}'
    '(?<![A-Za-z0-9])gsk_[A-Za-z0-9]{40,}'
    '(?<![A-Za-z0-9])xai-[A-Za-z0-9]{40,}'
    # clouds and services
    '(?<![A-Za-z0-9])(AKIA|ASIA)[0-9A-Z]{16}'
    'GOCSPX-[A-Za-z0-9_-]{28}'
    'sb_secret_[A-Za-z0-9_-]{10,}'
    'sbp_[A-Za-z0-9]{20,}'
    'vercel_[A-Za-z0-9_-]{20,}'
    'dop_v1_[a-f0-9]{64}'
    'npm_[A-Za-z0-9]{36}'
    'pypi-AgEIcHlwaS5vcmc[A-Za-z0-9_-]{50,}'
    '[sr]k_live_[A-Za-z0-9]{20,}'
    'whsec_[A-Za-z0-9]{32,}'
    'SG\.[A-Za-z0-9_-]{22}\.[A-Za-z0-9_-]{43}'
    'shpat_[a-fA-F0-9]{32}'
    'xox[abeoprs]-[A-Za-z0-9-]{10,}'
    'xapp-\d-[A-Za-z0-9-]{20,}'
    'hooks\.slack\.com/services/T[A-Z0-9]{6,}/B[A-Z0-9]{6,}/[A-Za-z0-9]{20,}'
    'discord(app)?\.com/api/webhooks/\d{15,}/[A-Za-z0-9_-]{50,}'
    '(?<!\d)\d{8,10}:AA[A-Za-z0-9_-]{33}'                        # Telegram bot token
    # keys and signed tokens
    '-----BEGIN [A-Z ]*PRIVATE KEY'
    'AGE-SECRET-KEY-1[A-Z0-9]{50,}'
    'PuTTY-User-Key-File-\d'
    'eyJhbGciOi[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{20,}\.'
    # connection strings with a password; Test-SecretLine drops the placeholders
    '(?i:(postgres(ql)?|mysql|mariadb|mongodb(\+srv)?|rediss?|amqps?|s?ftp|smtps?|https?)://(?<u>[^:@/\s"''`]*):(?<v>[^@/\s"''`]{6,})@(?<h>[^:/?\s"''`]*))'
    '(?i:(Server|Data Source|Host)\s*=[^;"''\r\n]+;[^"''\r\n]*?(Password|Pwd)\s*=(?<v>[^;"''\r\n]{6,}))'
    '(?i:AccountKey=[A-Za-z0-9+/]{60,})'
    # headers, assignments and command-line flags
    '(?i:secret_?access_?key["'']?\s*[=:]\s*["'']?[A-Za-z0-9/+]{40})'     # AWS secret access key
    '(?i:bearer\s+[A-Za-z0-9._~+/-]{24,})'
    '(?i:(api[_-]?key|secret|token|passw(or)?d)["'']?\s*[=:]\s*["'']?(?!process\.env|os\.environ|env\.|\$\{|\$env:)(?=[A-Za-z0-9_+/=.-]*\d)(?=[A-Za-z0-9_+/=.-]*[A-Za-z])[A-Za-z0-9_+/=.-]{24,})'
    '(?i:--(api[_-]?key|token|secret|password)["'',\s=]+["'']?(?=[A-Za-z0-9_+/=.-]*\d)[A-Za-z0-9_+/=.-]{16,})'
)
$secretPattern = ($secretPatterns | ForEach-Object { "(?:$_)" }) -join '|'
$secretPlaceholder = '(?i)x{8,}|\*{4,}|your[_-]|change[_-]?me|placeholder|EXAMPLE(KEY)?$'

function Test-SecretLine([string]$line) {
    if ($line -cnotmatch $secretPattern -or $line -match 'sync-allow-secret') { return $false }
    foreach ($m in [regex]::Matches($line, $secretPattern)) {
        $v = $m.Groups['v']
        if (-not $v.Success) { if ($m.Value -notmatch $secretPlaceholder) { return $true }; continue }
        $pw = $v.Value.Trim()
        # ${VAR}, <password>, [password], ***, and the words documentation uses
        if ($pw -match $secretPlaceholder -or $pw -match '^(<|\{|\[|\*{3}|(password|passwd|pass|pwd|secret|token|mypassword|password123)$)') { continue }
        # a variable: in a URL $NAME or %NAME% as a whole, in a Server=...; string anything starting so
        if ($m.Groups['u'].Success) {
            if ($pw -match '^(\$\{|\$\(|\$env:|\$[A-Za-z_]+$|%[^%]*%$)') { continue }
            if ($pw -eq $m.Groups['u'].Value -and $m.Groups['h'].Value -match '^(localhost|127\.0\.0\.1)$') { continue }
        } elseif ($pw -match '^[$%]') { continue }
        return $true
    }
    $false
}
