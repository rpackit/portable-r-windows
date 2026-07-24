param(
  [Parameter(Mandatory = $true)]
  [string]$RuntimePath
)

$ErrorActionPreference = "Stop"

if (-not $IsWindows -and $PSVersionTable.PSEdition -eq "Core") {
  throw "Portable R Windows verification requires Windows."
}

$runtime = (Resolve-Path -LiteralPath $RuntimePath).Path
$rscript = Join-Path $runtime "bin\Rscript.exe"
if (-not (Test-Path -LiteralPath $rscript -PathType Leaf)) {
  throw "Rscript.exe was not found at $rscript"
}

$env:LANG = "C"
$env:LC_ALL = "C"
$env:LC_CTYPE = "C"

$verificationParent = Split-Path $runtime -Parent
$verificationRoot = Join-Path $verificationParent ".verify-package"
$probeFile = Join-Path $verificationParent ".rpackit-probe.R"
$installFile = Join-Path $verificationParent ".rpackit-install.R"
$loadFile = Join-Path $verificationParent ".rpackit-load.R"
$previousPreference = $ErrorActionPreference

try {
  Set-Content -LiteralPath $probeFile -Encoding ASCII -Value @(
    'cat(normalizePath(R.home(), winslash = "/", mustWork = TRUE), "\n")'
    'cat(normalizePath(.libPaths()[1], winslash = "/", mustWork = TRUE), "\n")'
    'cat(R.version.string, "\n")'
  )
  $ErrorActionPreference = "Continue"
  $probeResult = & $rscript `
    --no-environ --no-init-file --no-restore --no-save `
    $probeFile 2>&1
  $probeExitCode = $LASTEXITCODE
  $ErrorActionPreference = $previousPreference
  if ($probeExitCode -ne 0) {
    throw "Rscript probe failed: $($probeResult -join [Environment]::NewLine)"
  }
  if ($probeResult.Count -lt 3) {
    throw "Rscript probe returned incomplete output."
  }

  $expectedHome = $runtime.Replace("\", "/").TrimEnd("/")
  $reportedHome = ([string]$probeResult[0]).Trim().TrimEnd("/")
  $reportedLibrary = ([string]$probeResult[1]).Trim().TrimEnd("/")
  if (-not $reportedHome.Equals(
      $expectedHome,
      [System.StringComparison]::OrdinalIgnoreCase
    )) {
    throw "R.home() is '$reportedHome'; expected '$expectedHome'."
  }
  if (-not $reportedLibrary.Equals(
      "$expectedHome/library",
      [System.StringComparison]::OrdinalIgnoreCase
    )) {
    throw ".libPaths()[1] is '$reportedLibrary'; expected '$expectedHome/library'."
  }

  if (Test-Path -LiteralPath $verificationRoot) {
    Remove-Item -LiteralPath $verificationRoot -Recurse -Force
  }
  New-Item -ItemType Directory -Path (Join-Path $verificationRoot "R") -Force |
    Out-Null
  Set-Content -LiteralPath (Join-Path $verificationRoot "DESCRIPTION") -Encoding ASCII -Value @(
    "Package: rpackitverify"
    "Version: 0.0.1"
    "Title: Portable Runtime Verification Package"
    "Description: A temporary package used to verify local library writes."
    "Author: rpackit maintainers"
    "Maintainer: rpackit maintainers <maintainers@example.invalid>"
    "License: MIT"
    "Encoding: UTF-8"
  )
  Set-Content -LiteralPath (Join-Path $verificationRoot "NAMESPACE") -Encoding ASCII -Value (
    "export(runtime_probe)"
  )
  Set-Content -LiteralPath (Join-Path $verificationRoot "R\probe.R") -Encoding ASCII -Value (
    "runtime_probe <- function() 'ok'"
  )
  $installExpression = "install.packages(" +
    "normalizePath('$($verificationRoot.Replace('\', '/'))', winslash='/')," +
    " repos=NULL, type='source', lib=.libPaths()[1], quiet=TRUE)"
  Set-Content -LiteralPath $installFile -Encoding ASCII -Value $installExpression
  $ErrorActionPreference = "Continue"
  $installResult = & $rscript `
    --no-environ --no-init-file --no-restore --no-save `
    $installFile 2>&1
  $installExitCode = $LASTEXITCODE
  $ErrorActionPreference = $previousPreference
  if ($installExitCode -ne 0) {
    throw "Temporary package install failed: $($installResult -join [Environment]::NewLine)"
  }
  Set-Content -LiteralPath $loadFile -Encoding ASCII -Value (
    "library(rpackitverify); stopifnot(identical(runtime_probe(), 'ok'))"
  )
  $ErrorActionPreference = "Continue"
  $loadResult = & $rscript `
    --no-environ --no-init-file --no-restore --no-save `
    $loadFile 2>&1
  $loadExitCode = $LASTEXITCODE
  $ErrorActionPreference = $previousPreference
  if ($loadExitCode -ne 0) {
    throw "Temporary package load failed: $($loadResult -join [Environment]::NewLine)"
  }
} finally {
  $installedPackage = Join-Path $runtime "library\rpackitverify"
  if (Test-Path -LiteralPath $installedPackage) {
    Remove-Item -LiteralPath $installedPackage -Recurse -Force
  }
  if (Test-Path -LiteralPath $verificationRoot) {
    Remove-Item -LiteralPath $verificationRoot -Recurse -Force
  }
  foreach ($file in @($probeFile, $installFile, $loadFile)) {
    if (Test-Path -LiteralPath $file) {
      Remove-Item -LiteralPath $file -Force
    }
  }
}

Write-Output "OK: $($probeResult[2])"
Write-Output "OK: R.home() and .libPaths() are runtime-local"
Write-Output "OK: a source package installed and loaded from the runtime library"
