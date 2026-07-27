$ErrorActionPreference = "Stop"

$temporary = [System.IO.Path]::GetFullPath(
  [System.IO.Path]::GetTempPath()
)
$testRoot = [System.IO.Path]::GetFullPath(
  (Join-Path $temporary "rpackit-archive-test-$([guid]::NewGuid().ToString('N'))")
)
if (
  -not $testRoot.StartsWith(
    $temporary,
    [System.StringComparison]::OrdinalIgnoreCase
  ) -or
  $testRoot -eq $temporary
) {
  throw "Refusing to use an unsafe test directory."
}

try {
  $source = Join-Path $testRoot "source tree"
  $archive = Join-Path $testRoot "portable-r-test.zip"
  $extracted = Join-Path $testRoot "extracted"
  $null = New-Item -ItemType Directory -Path (
    Join-Path $source "library\package"
  ) -Force
  $null = New-Item -ItemType Directory -Path (
    Join-Path $source "empty directory"
  ) -Force
  Set-Content -LiteralPath (
    Join-Path $source "bin.txt"
  ) -Value "runtime" -Encoding ASCII
  Set-Content -LiteralPath (
    Join-Path $source "library\package\DESCRIPTION"
  ) -Value "Package: fixture" -Encoding ASCII

  $result = & (Join-Path $PSScriptRoot "..\scripts\new-archive.ps1") `
    -RootPath $source `
    -ArchivePath $archive `
    -ArchiveRootName "portable-r-test"
  if ($result.files -ne 2 -or $result.directories -ne 3) {
    throw "Archive helper returned unexpected entry counts."
  }

  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $reader = [System.IO.Compression.ZipFile]::OpenRead($archive)
  try {
    $names = @($reader.Entries | ForEach-Object { $_.FullName })
  } finally {
    $reader.Dispose()
  }
  if ($names.Count -ne 6) {
    throw "Test ZIP contains the wrong number of entries."
  }
  if (@($names | Where-Object { $_.Contains("\") }).Count -ne 0) {
    throw "Test ZIP contains a backslash entry."
  }
  foreach ($expected in @(
    "portable-r-test/",
    "portable-r-test/empty directory/",
    "portable-r-test/library/package/",
    "portable-r-test/library/package/DESCRIPTION"
  )) {
    if ($expected -notin $names) {
      throw "Test ZIP is missing $expected."
    }
  }

  Expand-Archive -LiteralPath $archive -DestinationPath $extracted
  $description = Join-Path (
    Join-Path $extracted "portable-r-test"
  ) "library\package\DESCRIPTION"
  if (-not (Test-Path -LiteralPath $description -PathType Leaf)) {
    throw "The POSIX-entry ZIP did not extract correctly on Windows."
  }
} finally {
  $resolved = [System.IO.Path]::GetFullPath($testRoot)
  if (
    $resolved.StartsWith(
      $temporary,
      [System.StringComparison]::OrdinalIgnoreCase
    ) -and
    $resolved -ne $temporary -and
    (Test-Path -LiteralPath $resolved)
  ) {
    Remove-Item -LiteralPath $resolved -Recurse -Force
  }
}

Write-Output "OK: archive entries use portable POSIX separators"
Write-Output "OK: directories, empty directories, and files round-trip"
