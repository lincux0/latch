param(
  [Parameter(Mandatory)][string[]]$Paths,
  [Parameter(Mandatory)][string]$PfxPath,
  [Parameter(Mandatory)][string]$PfxPassword,
  [string]$TimestampUrl = ''
)

$ErrorActionPreference = 'Stop'

$pfx = (Resolve-Path $PfxPath).Path
$cert = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new(
  $pfx,
  $PfxPassword
)
if (-not $cert.HasPrivateKey) {
  throw "Signing certificate has no private key: $pfx"
}

foreach ($path in $Paths) {
  $resolved = (Resolve-Path $path).Path
  $parameters = @{
    FilePath = $resolved
    Certificate = $cert
    HashAlgorithm = 'SHA256'
  }
  if ($TimestampUrl) {
    $parameters.TimestampServer = $TimestampUrl
  }
  $result = Set-AuthenticodeSignature @parameters
  if ($null -eq $result.SignerCertificate) {
    throw "Signing failed for $resolved"
  }
  $verify = Get-AuthenticodeSignature -FilePath $resolved
  Write-Host "Signed $resolved : status=$($verify.Status) thumbprint=$($verify.SignerCertificate.Thumbprint)"
  if ($verify.Status -ne 'Valid') {
    throw "Signature verification failed for $resolved (status $($verify.Status): $($verify.StatusMessage))"
  }
}
