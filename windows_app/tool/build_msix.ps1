param(
  [Parameter(Mandatory)][string]$ReleaseDir,
  [Parameter(Mandatory)][string]$OutputDir,
  [string]$Version = '1.2.10.0',
  [string]$IdentityName = 'zavier.LatchVPS',
  [string]$Publisher = 'CN=880C5A09-57F8-4A18-8304-003AE41070AD',
  [string]$PublisherDisplayName = 'zavier',
  [string]$AppDisplayName = 'Latch VPS',
  [string]$SignPfx = '',
  [string]$SignPassword = '',
  [string]$TimestampUrl = '',
  [string]$MakeAppxPath = '',
  [string]$MakePriPath = '',
  [string]$SigntoolPath = ''
)

$ErrorActionPreference = 'Stop'

$toolDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$windowsAppDir = (Resolve-Path (Join-Path $toolDir '..')).Path
$msixDir = Join-Path $windowsAppDir 'msix'
$templatePath = Join-Path $msixDir 'AppxManifest.template.xml'
$assetsDir = Join-Path $msixDir 'Assets'
if (-not (Test-Path $templatePath)) { throw "Missing manifest template: $templatePath" }
if (-not (Test-Path $assetsDir)) { throw "Missing MSIX assets: $assetsDir" }

function Resolve-SdkTool {
  param([string]$ToolName, [string]$ExplicitPath)
  if ($ExplicitPath) {
    if (-not (Test-Path $ExplicitPath)) { throw "Explicit tool path not found: $ExplicitPath" }
    return (Resolve-Path $ExplicitPath).Path
  }
  $command = Get-Command $ToolName -ErrorAction SilentlyContinue
  if ($command) { return $command.Source }
  $roots = @(
    (Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'),
    (Join-Path $env:ProgramFiles 'Windows Kits\10\bin')
  ) | Where-Object { $_ -and (Test-Path $_) }
  foreach ($root in $roots) {
    $found = Get-ChildItem -Path $root -Recurse -Filter $ToolName -ErrorAction SilentlyContinue |
      Where-Object { $_.FullName -match '\\x64\\' } |
      Sort-Object FullName -Descending |
      Select-Object -First 1
    if ($found) { return $found.FullName }
  }
  throw "Windows SDK tool not found: $ToolName"
}

function Get-VcLibsFrameworkIdentity {
  $sdkDirs = @(
    (Join-Path ${env:ProgramFiles(x86)} 'Microsoft SDKs\Windows Kits\10\ExtensionSDKs\Microsoft.VCLibs.Desktop\14.0'),
    (Join-Path $env:ProgramFiles 'Microsoft SDKs\Windows Kits\10\ExtensionSDKs\Microsoft.VCLibs.Desktop\14.0')
  ) | Where-Object { $_ -and (Test-Path (Join-Path $_ 'SDKManifest.xml')) }
  foreach ($dir in $sdkDirs) {
    $raw = Get-Content -Raw -Encoding UTF8 (Join-Path $dir 'SDKManifest.xml')
    if ($raw -notmatch 'FrameworkIdentity-Retail\s*=\s*"(?<value>[^"]+)"') { continue }
    $value = $Matches['value']
    $nameMatch = [regex]::Match($value, 'Name\s*=\s*(?<v>[^,]+)')
    $minMatch = [regex]::Match($value, 'MinVersion\s*=\s*(?<v>[^,]+)')
    $pubMatch = [regex]::Match($value, "Publisher\s*=\s*'(?<v>[^']+)'")
    if (-not $pubMatch.Success) {
      $pubMatch = [regex]::Match($value, 'Publisher\s*=\s*"(?<v>[^"]+)"')
    }
    if ($nameMatch.Success -and $minMatch.Success -and $pubMatch.Success) {
      return [pscustomobject]@{
        Name = $nameMatch.Groups['v'].Value.Trim()
        MinVersion = $minMatch.Groups['v'].Value.Trim()
        Publisher = $pubMatch.Groups['v'].Value.Trim()
      }
    }
  }
  return [pscustomobject]@{
    Name = 'Microsoft.VCLibs.140.00.UWPDesktop'
    MinVersion = '14.0.24217.0'
    Publisher = 'CN=Microsoft Corporation, O=Microsoft Corporation, L=Redmond, S=Washington, C=US'
  }
}

$versionParts = $Version.Split('.')
if ($versionParts.Count -ne 4) {
  throw "MSIX Version must have four numeric parts, got: $Version"
}
$versionNumbers = @()
foreach ($part in $versionParts) {
  if ($part -notmatch '^\d{1,5}$') {
    throw "MSIX Version parts must be numeric, got: $Version"
  }
  $number = [int]$part
  if ($number -gt 65535) {
    throw "MSIX Version parts must be <= 65535, got: $Version"
  }
  $versionNumbers += $number
}
if ($versionNumbers[0] -lt 1 -or $versionNumbers[3] -ne 0) {
  throw "Microsoft Store MSIX Version must have a non-zero Major and Revision 0, got: $Version"
}

$release = (Resolve-Path $ReleaseDir).Path
New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
$output = (Resolve-Path $OutputDir).Path
$layout = Join-Path $output 'layout'
if (Test-Path $layout) { Remove-Item -Recurse -Force $layout }
New-Item -ItemType Directory -Force -Path $layout | Out-Null

foreach ($required in @('latch.exe', 'latch_core.dll', 'flutter_secure_storage_windows_plugin.dll', 'local_auth_windows_plugin.dll', 'data')) {
  if (-not (Test-Path (Join-Path $release $required))) {
    throw "Release directory is missing required file: $required"
  }
}

Copy-Item -Path (Join-Path $release '*') -Destination $layout -Recurse -Force
Copy-Item -Path $assetsDir -Destination (Join-Path $layout 'Assets') -Recurse -Force

$vclibs = Get-VcLibsFrameworkIdentity
Write-Host "VCLibs dependency: $($vclibs.Name) $($vclibs.MinVersion)"

function ConvertTo-XmlText([string]$Value) {
  return [System.Security.SecurityElement]::Escape($Value)
}

$manifest = Get-Content -Raw -Encoding UTF8 $templatePath
$manifest = $manifest.Replace('__IDENTITY_NAME__', (ConvertTo-XmlText $IdentityName))
$manifest = $manifest.Replace('__PUBLISHER__', (ConvertTo-XmlText $Publisher))
$manifest = $manifest.Replace('__VERSION__', (ConvertTo-XmlText $Version))
$manifest = $manifest.Replace('__PUBLISHER_DISPLAY_NAME__', (ConvertTo-XmlText $PublisherDisplayName))
$manifest = $manifest.Replace('__APP_DISPLAY_NAME__', (ConvertTo-XmlText $AppDisplayName))
$manifest = $manifest.Replace('__VCLIBS_NAME__', (ConvertTo-XmlText $vclibs.Name))
$manifest = $manifest.Replace('__VCLIBS_MIN_VERSION__', (ConvertTo-XmlText $vclibs.MinVersion))
$manifest = $manifest.Replace('__VCLIBS_PUBLISHER__', (ConvertTo-XmlText $vclibs.Publisher))
if ($manifest -match '__[A-Z0-9_]+__') {
  throw "Unresolved manifest placeholder: $($Matches[0])"
}
[xml]$null = $manifest
[System.IO.File]::WriteAllText(
  (Join-Path $layout 'AppxManifest.xml'),
  $manifest,
  [System.Text.UTF8Encoding]::new($false)
)
Copy-Item -Path (Join-Path $layout 'AppxManifest.xml') -Destination (Join-Path $output 'AppxManifest.xml') -Force

$makeAppx = Resolve-SdkTool -ToolName 'makeappx.exe' -ExplicitPath $MakeAppxPath
$makePri = Resolve-SdkTool -ToolName 'makepri.exe' -ExplicitPath $MakePriPath
Write-Host "makeappx: $makeAppx"
Write-Host "makepri: $makePri"

$priConfig = Join-Path $output 'priconfig.xml'
if (Test-Path $priConfig) { Remove-Item -Force $priConfig }
& $makePri createconfig /cf $priConfig /dq 'zh-CN' /pv 10.0 /o | Out-Host
if ($LASTEXITCODE -ne 0) { throw "makepri createconfig failed with exit code $LASTEXITCODE" }
$resourcesPri = Join-Path $output 'resources.pri'
if (Test-Path $resourcesPri) { Remove-Item -Force $resourcesPri }
& $makePri new /pr $layout /cf $priConfig /of $resourcesPri /o | Out-Host
if ($LASTEXITCODE -ne 0) { throw "makepri new failed with exit code $LASTEXITCODE" }
Copy-Item -Path $resourcesPri -Destination (Join-Path $layout 'resources.pri') -Force

$baseName = "LatchVPS-$Version-x64"
$msixPath = Join-Path $output "$baseName.msix"
if (Test-Path $msixPath) { Remove-Item -Force $msixPath }
& $makeAppx pack /d $layout /p $msixPath /o | Out-Host
if ($LASTEXITCODE -ne 0) { throw "makeappx pack failed with exit code $LASTEXITCODE" }

if ($SignPfx) {
  $signtool = Resolve-SdkTool -ToolName 'signtool.exe' -ExplicitPath $SigntoolPath
  Write-Host "signtool: $signtool"
  $signArgs = @('sign', '/fd', 'SHA256', '/f', $SignPfx, '/p', $SignPassword)
  if ($TimestampUrl) {
    $signArgs += @('/tr', $TimestampUrl, '/td', 'SHA256')
  }
  $signArgs += $msixPath
  & $signtool @signArgs | Out-Host
  if ($LASTEXITCODE -ne 0) { throw "signtool sign failed with exit code $LASTEXITCODE" }
  & $signtool verify /pa /v $msixPath | Out-Host
  if ($LASTEXITCODE -ne 0) { throw "signtool verify failed with exit code $LASTEXITCODE" }
}

$uploadStaging = Join-Path $output 'upload-staging'
if (Test-Path $uploadStaging) { Remove-Item -Recurse -Force $uploadStaging }
New-Item -ItemType Directory -Force -Path $uploadStaging | Out-Null
Copy-Item -Path $msixPath -Destination $uploadStaging
$uploadZip = Join-Path $output 'upload.zip'
if (Test-Path $uploadZip) { Remove-Item -Force $uploadZip }
Compress-Archive -Path (Join-Path $uploadStaging '*') -DestinationPath $uploadZip -CompressionLevel Optimal
$uploadPath = Join-Path $output "$baseName.msixupload"
if (Test-Path $uploadPath) { Remove-Item -Force $uploadPath }
Move-Item -Path $uploadZip -Destination $uploadPath -Force
Remove-Item -Recurse -Force $uploadStaging

$hash = (Get-FileHash -Algorithm SHA256 $msixPath).Hash.ToLowerInvariant()
"$hash  $baseName.msix" | Set-Content -Path "$msixPath.sha256" -Encoding ascii
Write-Host "Built MSIX: $msixPath ($((Get-Item $msixPath).Length) bytes)"
Write-Host "SHA-256: $hash"
Write-Host "Upload package: $uploadPath"
