# SuperAI connector for Codex (Windows PowerShell 5.1+)
# Usage:  irm https://superai.day/connect-files/codex.ps1 | iex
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
Write-Host 'SuperAI connector - Codex (Windows)' -ForegroundColor Magenta
Write-Host '------------------------------------'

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
  Warn 'No usable Node.js - downloading a portable build (no admin rights needed).'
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

# ------------------------------------------------------------- 3. install Codex
Step 'Step 3/3: Codex + config'
$existing = Get-Command codex -ErrorAction SilentlyContinue
if ($existing) {
  Ok "Codex already installed: $($existing.Source)"
} else {
  Write-Host '  installing @openai/codex from the mirror ...'
  & $npmCmd install -g '@openai/codex' --registry=$Registry
  if ($LASTEXITCODE -ne 0) {
    throw 'npm install failed. Check your network and try again.'
  }
  Ok 'Codex installed.'
}

# Ask npm where its global bin is instead of assuming %APPDATA%\npm.
$npmGlobalBin = ''
try { $npmGlobalBin = (& $npmCmd prefix -g 2>$null | Select-Object -First 1) } catch {}
if (-not $npmGlobalBin) { $npmGlobalBin = Join-Path $env:APPDATA 'npm' }
if ($env:Path -notlike "*$npmGlobalBin*") {
  $env:Path = "$npmGlobalBin;$env:Path"
  Add-UserPath $npmGlobalBin
}

# config.toml
$configDir = Join-Path $HOME '.codex'
$configPath = Join-Path $configDir 'config.toml'
New-Item -ItemType Directory -Force -Path $configDir | Out-Null

$out = New-Object System.Collections.Generic.List[string]
if (Test-Path $configPath) {
  $bak = "$configPath.bak-" + (Get-Date -Format 'yyyyMMddHHmmss')
  Copy-Item $configPath $bak
  Ok "Backup: $bak"

  $section = ''
  $skip = $false
  foreach ($line in (Get-Content $configPath -Encoding UTF8)) {
    $trim = $line.Trim()
    if ($trim -match '^\[(.+)\]$') {
      $section = $Matches[1].Trim()
      if ($section -eq 'model_providers.superai') { $skip = $true; continue }
      $skip = $false
    }
    if ($skip) { continue }
    if ($section -eq '' -and $trim -match '^(model|model_provider|review_model)\s*=') { continue }
    $out.Add($line)
  }
}

$header = @(
  'model = "gpt-6.2-sol"',
  'model_provider = "superai"',
  'review_model = "gpt-6.1-terra"',
  ''
) -join "`n"

$provider = @(
  '',
  '[model_providers.superai]',
  'name = "SuperAI"',
  "base_url = `"$BaseUrl/v1`"",
  'env_key = "SUPERAI_API_KEY"',
  'wire_api = "responses"',
  ''
) -join "`n"

$body = ''
if ($out.Count -gt 0) { $body = ($out -join "`n").Trim() + "`n" }
$text = $header + "`n" + $body + $provider
[IO.File]::WriteAllText($configPath, $text, (New-Object System.Text.UTF8Encoding($false)))
Ok "Saved $configPath"

# API key as a user environment variable
[Environment]::SetEnvironmentVariable('SUPERAI_API_KEY', $Key, 'User')
$env:SUPERAI_API_KEY = $Key
Ok 'Stored SUPERAI_API_KEY as a user environment variable.'

# Current Codex refuses to load a config that still uses the removed chat transport.
$chatLeft = Select-String -Path $configPath -Pattern 'wire_api\s*=\s*"chat"' -ErrorAction SilentlyContinue
if ($chatLeft) {
  Warn 'This config still has provider(s) with wire_api = "chat", which current Codex refuses to load.'
  Warn 'Change those entries to "responses" or remove them.'
}

$verifyCmd = $null
if ($existing) { $verifyCmd = $existing.Source }
if (-not $verifyCmd) {
  $guess = Join-Path $npmGlobalBin 'codex.cmd'
  if (Test-Path $guess) { $verifyCmd = $guess }
}
if ($verifyCmd) {
  try {
    $version = & $verifyCmd --version 2>$null
    if ($version) { Ok "codex --version: $version" }
  } catch {
    Warn 'Could not run codex --version from this session; it will work in a new terminal.'
  }
}

Write-Host ''
Write-Host 'Done.' -ForegroundColor Green
Write-Host '  Start a NEW terminal window, then run: codex'
Write-Host '  Default model: gpt-6.2-sol   (code review: gpt-6.1-terra)'
Write-Host '  Any other model: codex --model gpt-6.2-astra'
Write-Host '  codex --version only proves the binary runs; the first real request proves the config.'
Write-Host ''
