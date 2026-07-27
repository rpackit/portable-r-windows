param(
  [string]$RVersion = "4.6.1",
  [string]$OutputDir = "dist",
  [string]$InstallerPath,
  [string]$ReleaseTag,
  [switch]$SkipArchive
)

$ErrorActionPreference = "Stop"

if (-not $IsWindows -and $PSVersionTable.PSEdition -eq "Core") {
  throw "The portable R Windows builder must run on Windows."
}
if ($RVersion -notmatch "^[0-9]+\.[0-9]+\.[0-9]+$") {
  throw "RVersion must have the form x.y.z."
}
if (-not $ReleaseTag) {
  $ReleaseTag = "v$RVersion"
}
$releasePattern = "^v$([regex]::Escape($RVersion))(?:-r[1-9][0-9]*)?$"
if ($ReleaseTag -notmatch $releasePattern) {
  throw "ReleaseTag must be v$RVersion or a positive -rN revision."
}

function Write-Step([string]$Message) {
  Write-Host "==> $Message" -ForegroundColor Cyan
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$trustPath = Join-Path $repoRoot "trusted-installers.json"
$trustRegistry = Get-Content -LiteralPath $trustPath -Raw |
  ConvertFrom-Json
if ($trustRegistry.schema_version -ne "1") {
  throw "trusted-installers.json uses an unsupported schema version."
}
$trustedRecords = @(
  $trustRegistry.installers |
    Where-Object { $_.r_version -eq $RVersion }
)
if ($trustedRecords.Count -ne 1) {
  throw "R $RVersion is not uniquely pinned in trusted-installers.json."
}
$trustedInstaller = $trustedRecords[0]

if ([System.IO.Path]::IsPathRooted($OutputDir)) {
  $outputRoot = [System.IO.Path]::GetFullPath($OutputDir)
} else {
  $outputRoot = [System.IO.Path]::GetFullPath((Join-Path $repoRoot $OutputDir))
}
New-Item -ItemType Directory -Path $outputRoot -Force | Out-Null

$workRoot = Join-Path $outputRoot ".work"
$stagePath = Join-Path $workRoot "portable R stage"
$outputName = "portable-r-windows-x86_64-$RVersion"
$runtimePath = Join-Path $outputRoot $outputName
$archivePath = Join-Path $outputRoot "$outputName.zip"
$metadataPath = Join-Path $outputRoot "$outputName.metadata.json"
$checksumPath = "$archivePath.sha256"

foreach ($target in @($stagePath, $runtimePath)) {
  $fullTarget = [System.IO.Path]::GetFullPath($target)
  if (-not $fullTarget.StartsWith(
      $outputRoot.TrimEnd("\") + "\",
      [System.StringComparison]::OrdinalIgnoreCase
    )) {
    throw "Refusing to modify a path outside the output directory: $fullTarget"
  }
  if (Test-Path -LiteralPath $fullTarget) {
    Remove-Item -LiteralPath $fullTarget -Recurse -Force
  }
}
New-Item -ItemType Directory -Path $workRoot -Force | Out-Null

$sourceUrl = "https://cran.r-project.org/bin/windows/base/R-$RVersion-win.exe"
$fallbackUrl = "https://cran.r-project.org/bin/windows/base/old/$RVersion/R-$RVersion-win.exe"
if ($InstallerPath) {
  $installer = (Resolve-Path -LiteralPath $InstallerPath).Path
} else {
  $cacheRoot = Join-Path $outputRoot ".cache"
  New-Item -ItemType Directory -Path $cacheRoot -Force | Out-Null
  $installer = Join-Path $cacheRoot "R-$RVersion-win.exe"
  if (-not (Test-Path -LiteralPath $installer -PathType Leaf)) {
    Write-Step "Downloading official R $RVersion installer"
    try {
      Invoke-WebRequest -Uri $sourceUrl -OutFile $installer -UseBasicParsing
    } catch {
      Write-Host "Current release URL unavailable; trying CRAN archive."
      Invoke-WebRequest -Uri $fallbackUrl -OutFile $installer -UseBasicParsing
      $sourceUrl = $fallbackUrl
    }
  }
}
if (-not $InstallerPath -and
    $sourceUrl -notin @($trustedInstaller.source_urls)) {
  throw "Installer source URL is not pinned for R $RVersion."
}
Write-Step "Verifying installer checksum, signer, and timestamp"
$installerTrust = & (Join-Path $PSScriptRoot "verify-installer.ps1") `
  -InstallerPath $installer `
  -ExpectedSha256 $trustedInstaller.sha256 `
  -ExpectedSignerSubject $trustedInstaller.signer_subject `
  -RequireTimestamp
$installerHash = $installerTrust.sha256

Write-Step "Extracting the official installer into a path containing spaces"
New-Item -ItemType Directory -Path $stagePath -Force | Out-Null
$arguments = @(
  "/VERYSILENT"
  "/SUPPRESSMSGBOXES"
  "/NORESTART"
  "/CURRENTUSER"
  "/NOICONS"
  "/DIR=""$stagePath"""
)
$process = Start-Process `
  -FilePath $installer `
  -ArgumentList $arguments `
  -PassThru `
  -Wait `
  -WindowStyle Hidden
if ($process.ExitCode -ne 0) {
  throw "R installer exited with code $($process.ExitCode)."
}

Get-ChildItem -LiteralPath $stagePath -Filter "unins*" -File |
  Remove-Item -Force

& (Join-Path $PSScriptRoot "patch-rprofile.ps1") -RuntimePath $stagePath
Write-Step "Verifying the runtime at a path containing spaces"
& (Join-Path $PSScriptRoot "verify.ps1") -RuntimePath $stagePath

Write-Step "Relocating and verifying the runtime again"
$moved = $false
for ($attempt = 1; $attempt -le 10; $attempt++) {
  try {
    [System.IO.Directory]::Move($stagePath, $runtimePath)
    $moved = $true
    break
  } catch {
    if ($attempt -eq 10) {
      throw
    }
    Start-Sleep -Milliseconds 750
  }
}
if (-not $moved) {
  throw "Failed to relocate the runtime."
}
& (Join-Path $PSScriptRoot "verify.ps1") -RuntimePath $runtimePath

$manifest = [ordered]@{
  schema_version = "1"
  r_version = $RVersion
  platform = "windows"
  arch = "x86_64"
  r_home = "."
  rscript = "bin/Rscript.exe"
  library = "library"
  source_url = $sourceUrl
  source_sha256 = $installerHash
  source_signer_subject = $installerTrust.signer_subject
  source_signer_thumbprint = $installerTrust.signer_thumbprint
  source_timestamp_subject = $installerTrust.timestamp_subject
  built_at = [DateTime]::UtcNow.ToString("o")
}
$manifest |
  ConvertTo-Json -Depth 4 |
  Set-Content -LiteralPath (Join-Path $runtimePath "build-manifest.json") -Encoding ASCII

if (-not $SkipArchive) {
  Write-Step "Creating portable runtime archive"
  if (Test-Path -LiteralPath $archivePath) {
    Remove-Item -LiteralPath $archivePath -Force
  }
  & (Join-Path $PSScriptRoot "new-archive.ps1") `
    -RootPath $runtimePath `
    -ArchivePath $archivePath `
    -ArchiveRootName $outputName
  $artifactHash = (Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash.ToLower()
  "$artifactHash  $([System.IO.Path]::GetFileName($archivePath))" |
    Set-Content -LiteralPath $checksumPath -Encoding ASCII
  $artifactMetadata = [ordered]@{
    schema_version = "1"
    r_version = $RVersion
    platform = "windows"
    arch = "x86_64"
    artifact_url = "https://github.com/rpackit/runtime-win/releases/download/$ReleaseTag/$outputName.zip"
    sha256 = $artifactHash
    archive_format = "zip"
    r_home = $outputName
    rscript = "$outputName/bin/Rscript.exe"
    library = "$outputName/library"
  }
  $artifactMetadata |
    ConvertTo-Json -Depth 4 |
    Set-Content -LiteralPath $metadataPath -Encoding ASCII
  Write-Output "Archive: $archivePath"
  Write-Output "SHA256: $artifactHash"
}

Write-Output "Runtime: $runtimePath"
Write-Output "Build complete."
