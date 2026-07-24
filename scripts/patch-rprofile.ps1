param(
  [Parameter(Mandatory = $true)]
  [string]$RuntimePath
)

$ErrorActionPreference = "Stop"
$resolvedRuntime = (Resolve-Path -LiteralPath $RuntimePath).Path
$etcPath = Join-Path $resolvedRuntime "etc"
if (-not (Test-Path -LiteralPath $etcPath -PathType Container)) {
  New-Item -ItemType Directory -Path $etcPath | Out-Null
}

$profile = @'
# rpackit portable R configuration
# Keep binary and source package installs inside the relocated runtime.
.libPaths(.Library)

local({
  repositories <- getOption("repos")
  repositories["CRAN"] <- "https://cloud.r-project.org"
  options(repos = repositories)
})
'@

Set-Content `
  -LiteralPath (Join-Path $etcPath "Rprofile.site") `
  -Value $profile `
  -Encoding ASCII

Write-Output "Patched $resolvedRuntime\etc\Rprofile.site"
