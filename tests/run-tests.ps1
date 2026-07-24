param(
  [Parameter(Mandatory = $true)]
  [string]$RuntimePath
)

$ErrorActionPreference = "Stop"
& (Join-Path $PSScriptRoot "..\scripts\verify.ps1") -RuntimePath $RuntimePath
