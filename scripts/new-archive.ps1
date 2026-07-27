param(
  [Parameter(Mandatory = $true)]
  [string]$RootPath,
  [Parameter(Mandatory = $true)]
  [string]$ArchivePath,
  [Parameter(Mandatory = $true)]
  [string]$ArchiveRootName
)

$ErrorActionPreference = "Stop"

if ($ArchiveRootName -notmatch "^[A-Za-z0-9][A-Za-z0-9._-]*$") {
  throw "ArchiveRootName must be one safe path segment."
}

$root = (Resolve-Path -LiteralPath $RootPath).Path.TrimEnd("\")
if (-not (Test-Path -LiteralPath $root -PathType Container)) {
  throw "RootPath must name an existing directory."
}
$rootPrefix = $root + "\"
$archive = [System.IO.Path]::GetFullPath($ArchivePath)
$archiveParent = Split-Path $archive -Parent
if (-not (Test-Path -LiteralPath $archiveParent -PathType Container)) {
  throw "ArchivePath parent must be an existing directory."
}
if ($archive.StartsWith(
    $rootPrefix,
    [System.StringComparison]::OrdinalIgnoreCase
  )) {
  throw "ArchivePath may not be inside RootPath."
}
if (Test-Path -LiteralPath $archive) {
  throw "ArchivePath must not already exist."
}

$items = @(
  Get-ChildItem -LiteralPath $root -Recurse -Force
)
if ($items.Count -gt 200000) {
  throw "The runtime tree contains too many entries."
}
foreach ($item in $items) {
  if (
    ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0
  ) {
    throw "The runtime tree may not contain reparse points."
  }
}
$directories = @(
  $items |
    Where-Object { $_.PSIsContainer } |
    Sort-Object FullName
)
$files = @(
  $items |
    Where-Object { -not $_.PSIsContainer } |
    Sort-Object FullName
)
$totalBytes = ($files | Measure-Object -Property Length -Sum).Sum
if ($null -eq $totalBytes) {
  $totalBytes = 0
}
if ([decimal]$totalBytes -gt 10GB) {
  throw "The runtime tree exceeds the archive size bound."
}

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$completed = $false
$zip = $null
try {
  $zip = [System.IO.Compression.ZipFile]::Open(
    $archive,
    [System.IO.Compression.ZipArchiveMode]::Create
  )
  $null = $zip.CreateEntry("$ArchiveRootName/")
  foreach ($directory in $directories) {
    $relative = $directory.FullName.Substring($rootPrefix.Length).
      Replace("\", "/")
    $null = $zip.CreateEntry("$ArchiveRootName/$relative/")
  }
  foreach ($file in $files) {
    $relative = $file.FullName.Substring($rootPrefix.Length).
      Replace("\", "/")
    $entry = $zip.CreateEntry(
      "$ArchiveRootName/$relative",
      [System.IO.Compression.CompressionLevel]::Optimal
    )
    $input = $null
    $output = $null
    try {
      $input = [System.IO.File]::OpenRead($file.FullName)
      $output = $entry.Open()
      $input.CopyTo($output)
    } finally {
      if ($null -ne $output) {
        $output.Dispose()
      }
      if ($null -ne $input) {
        $input.Dispose()
      }
    }
  }
  $zip.Dispose()
  $zip = $null

  $reader = [System.IO.Compression.ZipFile]::OpenRead($archive)
  try {
    $entries = @($reader.Entries)
    if ($entries.Count -ne 1 + $directories.Count + $files.Count) {
      throw "The completed ZIP entry count is inconsistent."
    }
    foreach ($entry in $entries) {
      $name = $entry.FullName
      if (
        $name.Contains("\") -or
        -not $name.StartsWith(
          "$ArchiveRootName/",
          [System.StringComparison]::Ordinal
        ) -or
        $name.StartsWith("/") -or
        $name.Contains(":")
      ) {
        throw "The completed ZIP contains an unsafe entry name."
      }
      $parts = $name.TrimEnd("/").Split("/")
      if ($parts -contains "." -or $parts -contains "..") {
        throw "The completed ZIP contains a traversal segment."
      }
    }
  } finally {
    $reader.Dispose()
  }
  $completed = $true
} finally {
  if ($null -ne $zip) {
    $zip.Dispose()
  }
  if (-not $completed -and (Test-Path -LiteralPath $archive)) {
    Remove-Item -LiteralPath $archive -Force
  }
}

[pscustomobject]@{
  archive = $archive
  files = $files.Count
  directories = $directories.Count
  uncompressed_bytes = [long]$totalBytes
}
