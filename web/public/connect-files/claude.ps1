# SuperAI connector for Claude Code (Windows PowerShell 5.1+)
# Usage:  irm https://superai.day/connect-files/claude.ps1 | iex
# Re-running is safe: every file it edits is backed up first.
param([string]$Key = '')

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try {
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch {}

$BaseUrl = 'https://superai.day'
$Registry = 'https://registry.npmmirror.com'
$NodeVersion = 'v22.22.0'

function Step($msg) { Write-Host ''; Write-Host "==> $msg" -ForegroundColor Cyan }
function Ok($msg)   { Write-Host "  [ok] $msg" -ForegroundColor Green }
function Warn($msg) { Write-Host "  [!]  $msg" -ForegroundColor Yellow }

function Set-JsonProp($obj, $name, $value) {
  if ($null -eq $obj.PSObject.Properties[$name]) {
    $obj | Add-Member -NotePropertyName $name -NotePropertyValue $value
  } else {
    $obj.$name = $value
  }
}

# Persist a folder into the user's own PATH (HKCU\Environment) so new terminals
# find it. The current session's $env:Path change alone disappears on restart.
# The value is written back with its original type (REG_EXPAND_SZ stays
# REG_EXPAND_SZ) so entries like %USERPROFILE%\bin keep expanding.
function Add-UserPath($dir) {
  $dir = $dir.TrimEnd('\')
  if ([string]::IsNullOrWhiteSpace($dir)) { return }
  $key = $null
  try {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
    if ($null -eq $key) { throw 'cannot open HKCU\Environment' }
    $hasPath = $key.GetValueNames() -contains 'Path'
    $kind = if ($hasPath) { $key.GetValueKind('Path') } else { [Microsoft.Win32.RegistryValueKind]::ExpandString }
    $raw = if ($hasPath) { [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) } else { '' }
    $parts = @()
    if (-not [string]::IsNullOrWhiteSpace($raw)) { $parts = $raw.Split(';') }
    foreach ($p in $parts) {
      if ($p.Trim().TrimEnd('\') -ieq $dir) {
        Ok "Already on your user PATH: $dir"
        return
      }
    }
    $new = if ([string]::IsNullOrWhiteSpace($raw)) { $dir } else { $raw.TrimEnd(';') + ';' + $dir }
    $key.SetValue('Path', $new, $kind)
    Ok "Added to your user PATH (new terminals): $dir"
    try {
      if (-not ('SuperAI.NativeMethods' -as [type])) {
        Add-Type -Namespace SuperAI -Name NativeMethods -MemberDefinition '[DllImport("user32.dll", SetLastError=true, CharSet=CharSet.Auto)] public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);'
      }
      $res = [UIntPtr]::Zero
      [SuperAI.NativeMethods]::SendMessageTimeout([IntPtr]0xffff, 0x1A, [UIntPtr]::Zero, 'Environment', 2, 3000, [ref]$res) | Out-Null
    } catch {}
  } catch {
    Warn "Could not update your user PATH automatically: $($_.Exception.Message)"
    Warn "Add this folder to PATH manually: $dir"
  } finally {
    if ($key) { $key.Close() }
  }
}

Write-Host ''
Write-Host 'SuperAI connector - Claude Code (Windows)' -ForegroundColor Magenta
Write-Host '------------------------------------------'

# ---------------------------------------------------------------- 1. API key
Step 'Step 1/3: your SuperAI API key'
if ([string]::IsNullOrWhiteSpace($Key)) {
  Write-Host '  Create one here: SuperAI console -> API Keys (starts with sk-)'
  Write-Host -NoNewline '  Paste your API key: '
  $Key = Read-Host
} else {
  Ok 'Using the API key that was passed in.'
}
$Key = $Key.Trim()
if ([string]::IsNullOrWhiteSpace($Key)) {
  # throw, not exit: under `irm | iex` an exit would close the user's window.
  throw 'No API key provided. Aborted.'
}
if (-not $Key.StartsWith('sk-')) {
  Warn 'The key does not start with "sk-" - continuing anyway.'
}

# ---------------------------------------------------------------- 2. Node.js
Step 'Step 2/3: checking Node.js (>= 22)'
$nodeDir = Join-Path $env:LOCALAPPDATA 'SuperAI\node'
$nodeExe = $null

$cmd = Get-Command node -ErrorAction SilentlyContinue
if ($cmd) { $nodeExe = $cmd.Source }
if (-not $nodeExe -and (Test-Path $nodeDir)) {
  $found = Get-ChildItem $nodeDir -Recurse -Filter 'node.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($found) { $nodeExe = $found.FullName }
}

$nodeOk = $false
if ($nodeExe) {
  $ver = (& $nodeExe -v) -replace '\s', ''
  if ($ver -match '^v(\d+)\.' -and [int]$Matches[1] -ge 22) {
    $nodeOk = $true
    Ok "Node $ver found: $nodeExe"
  } else {
    Warn "Node $ver is too old (need >= 22); installing a portable copy."
  }
}

if (-not $nodeOk) {
  Warn "No usable Node.js - downloading a portable build (no admin rights needed)."
  New-Item -ItemType Directory -Force -Path $nodeDir | Out-Null
  $zip = Join-Path $env:TEMP 'superai-node.zip'
  $url = "$Registry/-/binary/node/$NodeVersion/node-$NodeVersion-win-x64.zip"
  Write-Host "  downloading $url"
  Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing
  Expand-Archive -Path $zip -DestinationPath $nodeDir -Force
  Remove-Item $zip -ErrorAction SilentlyContinue
  $found = Get-ChildItem $nodeDir -Recurse -Filter 'node.exe' | Select-Object -First 1
  if (-not $found) { throw 'Failed to unpack Node.js. Aborted.' }
  $nodeExe = $found.FullName
  Ok "Portable Node.js installed: $nodeExe"
}

$nodeBin = Split-Path $nodeExe
if ($env:Path -notlike "*$nodeBin*") { $env:Path = "$nodeBin;$env:Path" }
if ($nodeExe.StartsWith($nodeDir, [StringComparison]::OrdinalIgnoreCase)) { Add-UserPath $nodeBin }
$npmCmd = Join-Path $nodeBin 'npm.cmd'
if (-not (Test-Path $npmCmd)) { throw "npm not found next to Node.js ($npmCmd). Aborted." }

# ------------------------------------------------------- 3. install Claude Code
Step 'Step 3/3: Claude Code + settings'
$existing = Get-Command claude -ErrorAction SilentlyContinue
if ($existing) {
  Ok "Claude Code already installed: $($existing.Source)"
} else {
  Write-Host "  installing @anthropic-ai/claude-code from the mirror ..."
  & $npmCmd install -g '@anthropic-ai/claude-code' --registry=$Registry
  if ($LASTEXITCODE -ne 0) {
    throw 'npm install failed. Check your network and try again.'
  }
  Ok 'Claude Code installed.'
}

# Ask npm where its global bin is instead of assuming %APPDATA%\npm.
$npmGlobalBin = ''
try { $npmGlobalBin = (& $npmCmd prefix -g 2>$null | Select-Object -First 1) } catch {}
if (-not $npmGlobalBin) { $npmGlobalBin = Join-Path $env:APPDATA 'npm' }
if ($env:Path -notlike "*$npmGlobalBin*") {
  $env:Path = "$npmGlobalBin;$env:Path"
  Add-UserPath $npmGlobalBin
}

# settings.json
$settingsDir = Join-Path $HOME '.claude'
$settingsPath = Join-Path $settingsDir 'settings.json'
New-Item -ItemType Directory -Force -Path $settingsDir | Out-Null

$settings = $null
if (Test-Path $settingsPath) {
  $bak = "$settingsPath.bak-" + (Get-Date -Format 'yyyyMMddHHmmss')
  Copy-Item $settingsPath $bak
  Ok "Backup: $bak"
  try {
    $settings = Get-Content $settingsPath -Raw -Encoding UTF8 | ConvertFrom-Json
  } catch {
    Warn 'Existing settings.json is not valid JSON; writing a fresh one (backup kept).'
    $settings = $null
  }
}
if ($null -eq $settings) { $settings = New-Object psobject }

$envProp = $settings.PSObject.Properties['env']
if ($null -eq $envProp -or $null -eq $envProp.Value -or $envProp.Value -isnot [System.Management.Automation.PSCustomObject]) {
  if ($null -eq $envProp) {
    Set-JsonProp $settings 'env' (New-Object psobject)
  } else {
    $settings.env = New-Object psobject
  }
}

Set-JsonProp $settings.env 'ANTHROPIC_BASE_URL' $BaseUrl
Set-JsonProp $settings.env 'ANTHROPIC_AUTH_TOKEN' $Key
Set-JsonProp $settings.env 'ANTHROPIC_DEFAULT_OPUS_MODEL' 'claude-opus-5-5'
Set-JsonProp $settings.env 'ANTHROPIC_DEFAULT_SONNET_MODEL' 'claude-sonnet-5-5'
Set-JsonProp $settings.env 'ANTHROPIC_DEFAULT_HAIKU_MODEL' 'claude-haiku-5-5'

# Stale Anthropic vars would silently win over the values above:
# ANTHROPIC_API_KEY is sent as x-api-key (the server prefers it over the Bearer
# token), ANTHROPIC_MODEL overrides the /model seats, and the Bedrock/Vertex
# switches bypass the base URL entirely. The backup keeps the originals.
$stale = @(
  'ANTHROPIC_API_KEY',
  'ANTHROPIC_MODEL',
  'ANTHROPIC_SMALL_FAST_MODEL',
  'CLAUDE_CODE_USE_BEDROCK',
  'CLAUDE_CODE_USE_VERTEX'
)
$removed = @()
foreach ($name in $stale) {
  if ($null -ne $settings.env.PSObject.Properties[$name]) {
    $settings.env.PSObject.Properties.Remove($name)
    $removed += $name
  }
}
if ($removed.Count -gt 0) {
  Ok ('Removed stale settings: ' + ($removed -join ', ') + ' (originals in the backup)')
}

$json = $settings | ConvertTo-Json -Depth 12
[IO.File]::WriteAllText($settingsPath, $json, (New-Object System.Text.UTF8Encoding($false)))
Ok "Saved $settingsPath"

# verify
$verifyCmd = $null
if ($existing) { $verifyCmd = $existing.Source }
if (-not $verifyCmd) {
  $guess = Join-Path $npmGlobalBin 'claude.cmd'
  if (Test-Path $guess) { $verifyCmd = $guess }
}
if ($verifyCmd) {
  try {
    $version = & $verifyCmd --version 2>$null
    if ($version) { Ok "claude --version: $version" }
  } catch {
    Warn 'Could not run claude --version from this session; it will work in a new terminal.'
  }
}

Write-Host ''
Write-Host 'Done.' -ForegroundColor Green
Write-Host '  Start a NEW terminal window, then run: claude'
Write-Host '  Switch models inside Claude Code: /model opus | /model sonnet | /model haiku'
Write-Host '  Any other model: claude --model claude-fable-5-1'
Write-Host '  If your PowerShell profile sets ANTHROPIC_API_KEY or ANTHROPIC_MODEL, remove those lines.'
Write-Host ''
