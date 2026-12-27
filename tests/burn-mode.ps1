# Runs tests/burn-mode.py: what expansions/burn-mode/vendors.py refuses. No network, no GPT, no Gemini, nothing is sent.
# Whether the vendors' programs really keep to the limits is checked by `vendors.py probe` on the user's computer.
# Run by CI and by hand: pwsh -File tests/burn-mode.ps1
$env:PYTHONIOENCODING = 'utf-8'
python (Join-Path $PSScriptRoot 'burn-mode.py')
exit $LASTEXITCODE
