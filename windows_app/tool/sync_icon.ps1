param(
  [switch]$Check
)

$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$windowsAppDir = (Resolve-Path (Join-Path $scriptDir '..')).Path
$repoRoot = (Resolve-Path (Join-Path $windowsAppDir '..')).Path
$sourcePng = Join-Path $repoRoot 'assets\branding\app_icon.png'
$targetPng = Join-Path $windowsAppDir 'assets\branding\app_icon.png'
$targetIco = Join-Path $windowsAppDir 'windows\runner\resources\app_icon.ico'
$iconSizes = @(16, 24, 32, 48, 64, 128, 256)

function Test-LatchIcon {
  param([string]$IcoPath)

  if (-not (Test-Path $IcoPath)) {
    throw "Missing Windows icon: $IcoPath"
  }
  $bytes = [System.IO.File]::ReadAllBytes($IcoPath)
  if ($bytes.Length -lt 6) {
    throw "Windows icon is too small: $IcoPath"
  }
  $reserved = [System.BitConverter]::ToUInt16($bytes, 0)
  $type = [System.BitConverter]::ToUInt16($bytes, 2)
  $count = [System.BitConverter]::ToUInt16($bytes, 4)
  if ($reserved -ne 0 -or $type -ne 1) {
    throw "Invalid ICO header: reserved=$reserved type=$type"
  }
  if ($count -ne $iconSizes.Count) {
    throw "Expected $($iconSizes.Count) icon entries, found $count"
  }
  $found = [System.Collections.Generic.HashSet[int]]::new()
  for ($i = 0; $i -lt $count; $i++) {
    $entry = 6 + $i * 16
    $width = [int]$bytes[$entry]
    $height = [int]$bytes[$entry + 1]
    if ($width -eq 0) { $width = 256 }
    if ($height -eq 0) { $height = 256 }
    if ($width -ne $height) {
      throw "Icon entry $i is not square: ${width}x${height}"
    }
    $dataSize = [System.BitConverter]::ToUInt32($bytes, $entry + 8)
    $dataOffset = [System.BitConverter]::ToUInt32($bytes, $entry + 12)
    if ($dataSize -eq 0 -or $dataOffset + $dataSize -gt $bytes.Length) {
      throw "Icon entry $i has invalid data bounds"
    }
    [void]$found.Add($width)
  }
  foreach ($size in $iconSizes) {
    if (-not $found.Contains($size)) {
      throw "Missing ${size}x${size} icon entry"
    }
  }
}

function New-LatchIcon {
  param([string]$PngPath, [string]$IcoPath)

  try {
    Add-Type -AssemblyName System.Drawing
  } catch {
    Add-Type -AssemblyName System.Drawing.Common
  }

  $sourceImage = [System.Drawing.Image]::FromFile($PngPath)
  $pngEntries = [System.Collections.Generic.List[byte[]]]::new()
  try {
    foreach ($size in $iconSizes) {
      $bitmap = [System.Drawing.Bitmap]::new($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
      try {
        $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
        try {
          $graphics.Clear([System.Drawing.Color]::Transparent)
          $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
          $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
          $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
          $graphics.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
          $graphics.DrawImage($sourceImage, 0, 0, $size, $size)
        } finally {
          $graphics.Dispose()
        }
        $imageStream = [System.IO.MemoryStream]::new()
        try {
          $bitmap.Save($imageStream, [System.Drawing.Imaging.ImageFormat]::Png)
          $pngEntries.Add($imageStream.ToArray())
        } finally {
          $imageStream.Dispose()
        }
      } finally {
        $bitmap.Dispose()
      }
    }
  } finally {
    $sourceImage.Dispose()
  }

  $iconStream = [System.IO.MemoryStream]::new()
  $writer = [System.IO.BinaryWriter]::new($iconStream)
  try {
    $writer.Write([UInt16]0)
    $writer.Write([UInt16]1)
    $writer.Write([UInt16]$iconSizes.Count)
    $offset = 6 + 16 * $iconSizes.Count
    for ($i = 0; $i -lt $iconSizes.Count; $i++) {
      $size = $iconSizes[$i]
      $data = $pngEntries[$i]
      $dimension = if ($size -ge 256) { [byte]0 } else { [byte]$size }
      $writer.Write([byte]$dimension)
      $writer.Write([byte]$dimension)
      $writer.Write([byte]0)
      $writer.Write([byte]0)
      $writer.Write([UInt16]1)
      $writer.Write([UInt16]32)
      $writer.Write([UInt32]$data.Length)
      $writer.Write([UInt32]$offset)
      $offset += $data.Length
    }
    foreach ($data in $pngEntries) {
      $writer.Write([byte[]]$data, 0, $data.Length)
    }
    $writer.Flush()
    [System.IO.File]::WriteAllBytes($IcoPath, $iconStream.ToArray())
  } finally {
    $writer.Dispose()
    $iconStream.Dispose()
  }
}

if ($Check) {
  if (-not (Test-Path $sourcePng)) { throw "Missing shared brand icon: $sourcePng" }
  if (-not (Test-Path $targetPng)) { throw "Missing Windows icon PNG: $targetPng" }
  $sourceHash = (Get-FileHash -Algorithm SHA256 $sourcePng).Hash
  $targetHash = (Get-FileHash -Algorithm SHA256 $targetPng).Hash
  if ($sourceHash -ne $targetHash) {
    throw 'Windows app icon PNG is out of sync with assets/branding/app_icon.png; run tool/sync_icon.ps1'
  }
  Test-LatchIcon -IcoPath $targetIco
  Write-Host "Latch Windows icon assets are in sync. SHA-256: $sourceHash"
  exit 0
}

New-Item -ItemType Directory -Force -Path (Split-Path -Parent $targetPng) | Out-Null
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $targetIco) | Out-Null
Copy-Item -Force -Path $sourcePng -Destination $targetPng
New-LatchIcon -PngPath $sourcePng -IcoPath $targetIco
Test-LatchIcon -IcoPath $targetIco
Write-Host "Synced Windows icon assets from $sourcePng"
