#Requires -Version 7.5
# Starts Pi with a local model in the current folder: pwsh -File <this folder>/start.ps1 [arguments for Pi]
# Starts Ollama with its cloud off if it is not running, and stops it again afterwards: a loaded model holds the
# graphics card. Copies gate.ts, settings.json, models.json and AGENTS.md from this folder to ~/.pi/local-llm each time,
# so the reviewed version is the one in use. Your own ~/.pi/agent stays as it is. Installs and downloads nothing.
$ErrorActionPreference = 'Stop'
$base = 'qwen3.5:4b'        # the model as downloaded
$context = 32768            # tokens; must fit into the video memory together with the model
$url = 'http://127.0.0.1:11434'
function Stop-With([string]$Why) { Write-Host "Not started: $Why" -ForegroundColor Red; exit 1 }
function Get-Api([string]$Path) { Invoke-RestMethod "$url$Path" -NoProxy -MaximumRedirection 0 -TimeoutSec 5 }
function Test-Server { try { [bool](Get-Api '/api/version') } catch { $false } }

$ollama = (Get-Command ollama -ErrorAction Ignore).Source ?? "$env:LOCALAPPDATA\Programs\Ollama\ollama.exe"
if (-not (Test-Path $ollama)) { Stop-With 'Ollama is not installed (ollama.com/download).' }
if (-not (Get-Command pi -ErrorAction Ignore)) { Stop-With 'Pi is not installed (npm install -g --ignore-scripts @earendil-works/pi-coding-agent).' }

$env:OLLAMA_HOST = '127.0.0.1:11434'
$server = $null
$code = 1
try {
    if (-not (Test-Server)) {
        # Flash attention and q8_0 halve the memory of the context; one request at a time.
        $env:OLLAMA_NO_CLOUD = '1'; $env:OLLAMA_FLASH_ATTENTION = '1'; $env:OLLAMA_KV_CACHE_TYPE = 'q8_0'
        # Without LLAMA_ARG_CACHE_RAM the engine keeps old requests in normal memory, up to 8 GB.
        $env:LLAMA_ARG_CACHE_RAM = '0'; $env:OLLAMA_NUM_PARALLEL = '1';
        # In this window, so closing the window ends it too.
        $log = Join-Path ([IO.Path]::GetTempPath()) 'local-llm-server'
        $server = Start-Process $ollama serve -NoNewWindow -PassThru -RedirectStandardOutput "$log.out.txt" -RedirectStandardError "$log.txt"
        foreach ($try in 1..60) { if ((Test-Server) -or $server.HasExited) { break }; Start-Sleep -Milliseconds 500 }
        if (-not (Test-Server)) { Stop-With 'Ollama does not answer.' }
    }
    if ((Get-Api '/api/status').cloud.disabled -isnot [bool] -or -not (Get-Api '/api/status').cloud.disabled) {
        Stop-With "Ollama's cloud is on. Set OLLAMA_NO_CLOUD=1 for your account and restart Ollama."
    }
    if ($base -notin (Get-Api '/api/tags').models.name) { Stop-With "the model is missing. Get it with: ollama pull $base" }
    # The same model without its part for pictures and with a longer context; takes no extra disk. Made anew each time,
    # so a change of $base or $context above counts at once.
    $recipe = @(& $ollama show --modelfile $base)
    $weights = @($recipe | Where-Object { $_ -like 'FROM *' })
    $family = @($recipe | Where-Object { $_ -match '^(RENDERER|PARSER) ' })
    if ($weights.Count -notin 1, 2 -or $family.Count -ne 2) {
        Stop-With "$base is built differently from the models this script knows (Qwen 3.5). Prepare it with a Modelfile of its own."
    }
    $file = New-TemporaryFile
    @($weights[0]; 'TEMPLATE {{ .Prompt }}'; $family; "PARAMETER num_ctx $context"; 'PARAMETER num_gpu 99'; 'PARAMETER temperature 0.6'; 'PARAMETER top_k 20'; 'PARAMETER top_p 0.95') | Set-Content $file
    $said = & $ollama create local-agent -f $file 2>&1
    $failed = $LASTEXITCODE; Remove-Item $file
    if ($failed) { Stop-With "could not prepare the model: $($said | Select-Object -Last 1)" }
    $agent = Join-Path $HOME '.pi/local-llm'
    New-Item -ItemType Directory -Force (Join-Path $agent 'extensions') | Out-Null
    foreach ($name in 'settings.json', 'models.json', 'AGENTS.md') { Copy-Item (Join-Path $PSScriptRoot $name) $agent -Force }
    Copy-Item (Join-Path $PSScriptRoot 'gate.ts') (Join-Path $agent 'extensions') -Force
    Write-Host 'The first answer can take a minute: the model is being loaded.'
    # --no-skills: a list of skills made for large models would fill the first request.
    # --session-dir: otherwise a project's own settings may say where the conversation is saved.
    & pi --offline --no-skills --agent-dir $agent --session-dir (Join-Path $agent 'sessions') @args
    $code = $LASTEXITCODE
} finally {
    if ($server -and -not $server.HasExited) { $server.Kill($true) }
}
exit $code
