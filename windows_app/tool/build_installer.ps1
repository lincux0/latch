param(
  [Parameter(Mandatory)][string]$ReleaseDir,
  [Parameter(Mandatory)][string]$OutputDir,
  [string]$AppVersion = '1.2.10.1',
  [string]$IsccPath = '',
  [switch]$ChecksumOnly
)

$ErrorActionPreference = 'Stop'

if ($AppVersion -notmatch '^\d+\.\d+\.\d+\.\d+$') {
  throw "Invalid AppVersion format (expected x.y.z.w): $AppVersion"
}

$toolDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$windowsAppDir = (Resolve-Path (Join-Path $toolDir '..')).Path
$setupName = 'Latch-Setup-x64.exe'

if (-not (Test-Path $OutputDir)) {
  New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
}
$output = (Resolve-Path $OutputDir).Path
$setupPath = Join-Path $output $setupName
$checksumPath = "$setupPath.sha256"

function Write-InstallerChecksum {
  if (-not (Test-Path $setupPath)) {
    throw "Installer not found for checksum: $setupPath"
  }
  $hash = (Get-FileHash -Algorithm SHA256 $setupPath).Hash.ToLowerInvariant()
  "$hash  $setupName" | Set-Content -Path $checksumPath -Encoding ascii
  Write-Host "SHA-256: $hash  $setupName"
}

if ($ChecksumOnly) {
  Write-InstallerChecksum
  exit 0
}

$release = (Resolve-Path $ReleaseDir).Path
$issPath = Join-Path $windowsAppDir 'packaging\latch.iss'
$iconPath = Join-Path $windowsAppDir 'windows\runner\resources\app_icon.ico'
if (-not (Test-Path $issPath)) { throw "Missing Inno Setup script: $issPath" }
if (-not (Test-Path $iconPath)) { throw "Missing installer icon: $iconPath" }

if (-not $IsccPath) {
  $command = Get-Command iscc.exe -ErrorAction SilentlyContinue
  if ($command) {
    $IsccPath = $command.Source
  } else {
    $candidate = Get-ChildItem -Path 'C:\Program Files (x86)\Inno Setup*\ISCC.exe', 'C:\Program Files\Inno Setup*\ISCC.exe' -ErrorAction SilentlyContinue |
      Sort-Object FullName -Descending |
      Select-Object -First 1
    if ($candidate) {
      $IsccPath = $candidate.FullName
    }
  }
}
if (-not $IsccPath -or -not (Test-Path $IsccPath)) {
  throw 'ISCC.exe not found; install Inno Setup or pass -IsccPath.'
}

function Convert-ToInnoPath([string]$PathValue) {
  return ($PathValue -replace '\\', '/')
}

$arguments = @(
  "/DAppVersion=$AppVersion",
  "/DReleaseDir=$(Convert-ToInnoPath $release)",
  "/DOutputDir=$(Convert-ToInnoPath $output)",
  "/DIconFile=$(Convert-ToInnoPath $iconPath)",
  '/Qp',
  $issPath
)
& $IsccPath @arguments
if ($LASTEXITCODE -ne 0) {
  throw "ISCC failed with exit code $LASTEXITCODE"
}
if (-not (Test-Path $setupPath)) {
  throw "Installer was not created: $setupPath"
}
Write-Host "Built installer: $setupPath ($((Get-Item $setupPath).Length) bytes)"
Write-InstallerChecksum
