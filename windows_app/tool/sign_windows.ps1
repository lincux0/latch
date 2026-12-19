param(
  [Parameter(Mandatory)][string[]]$Paths,
  [Parameter(Mandatory)][string]$PfxPath,
  [Parameter(Mandatory)][string]$PfxPassword,
  [string]$TimestampUrl = '',
  [string]$SigntoolPath = ''
)

$ErrorActionPreference = 'Stop'

function Resolve-Signtool([string]$ExplicitPath) {
  if ($ExplicitPath) {
    if (-not (Test-Path $ExplicitPath)) { throw "signtool.exe not found: $ExplicitPath" }
    return (Resolve-Path $ExplicitPath).Path
  }
  $command = Get-Command signtool.exe -ErrorAction SilentlyContinue
  if ($command) { return $command.Source }
  $roots = @(
    (Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'),
    (Join-Path $env:ProgramFiles 'Windows Kits\10\bin')
  ) | Where-Object { $_ -and (Test-Path $_) }
  foreach ($root in $roots) {
    $found = Get-ChildItem -Path $root -Recurse -Filter 'signtool.exe' -ErrorAction SilentlyContinue |
      Where-Object { $_.FullName -match '\\x64\\' } |
      Sort-Object FullName -Descending |
      Select-Object -First 1
    if ($found) { return $found.FullName }
  }
  throw 'signtool.exe not found; install Windows SDK or pass -SigntoolPath.'
}

$pfx = (Resolve-Path $PfxPath).Path
$signtool = Resolve-Signtool $SigntoolPath
$cert = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new(
  $pfx,
  $PfxPassword
)
try {
  if (-not $cert.HasPrivateKey) {
    throw "Signing certificate has no private key: $pfx"
  }
  foreach ($path in $Paths) {
    $resolved = (Resolve-Path $path).Path
    $signArgs = @('sign', '/fd', 'SHA256', '/f', $pfx, '/p', $PfxPassword)
    if ($TimestampUrl) {
      $signArgs += @('/tr', $TimestampUrl, '/td', 'SHA256')
    }
    $signArgs += $resolved
    & $signtool @signArgs | Out-Host
    if ($LASTEXITCODE -ne 0) {
      throw "signtool sign failed for $resolved with exit code $LASTEXITCODE"
    }
    $verify = Get-AuthenticodeSignature -FilePath $resolved
    $hasTimestamp = $null -ne $verify.TimeStamperCertificate
    Write-Host "Signed $resolved : status=$($verify.Status) thumbprint=$($verify.SignerCertificate.Thumbprint) timestamped=$hasTimestamp"
    if ($verify.Status -ne 'Valid') {
      throw "Signature verification failed for $resolved (status $($verify.Status): $($verify.StatusMessage))"
    }
    if ($TimestampUrl -and -not $hasTimestamp) {
      throw "Timestamp verification failed for ${resolved}: expected RFC 3161 timestamp certificate"
    }
  }
} finally {
  $cert.Dispose()
}
