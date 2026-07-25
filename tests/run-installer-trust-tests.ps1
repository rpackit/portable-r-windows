param(
  [string]$SignedFile = "$env:WINDIR\System32\notepad.exe"
)

$ErrorActionPreference = "Stop"
$signedPath = (Resolve-Path -LiteralPath $SignedFile).Path
$signature = Get-AuthenticodeSignature -LiteralPath $signedPath
if ($signature.Status -ne [System.Management.Automation.SignatureStatus]::Valid) {
  throw "Test fixture is not Authenticode-signed: $signedPath"
}
$hash = (
  Get-FileHash -LiteralPath $signedPath -Algorithm SHA256
).Hash.ToLowerInvariant()
$verifier = Join-Path $PSScriptRoot "..\scripts\verify-installer.ps1"

$result = & $verifier `
  -InstallerPath $signedPath `
  -ExpectedSha256 $hash `
  -ExpectedSignerSubject $signature.SignerCertificate.Subject
if ($result.sha256 -ne $hash) {
  throw "Valid signed-file verification returned the wrong hash."
}

$wrongHashRejected = $false
try {
  & $verifier `
    -InstallerPath $signedPath `
    -ExpectedSha256 ("0" * 64) `
    -ExpectedSignerSubject $signature.SignerCertificate.Subject
} catch {
  $wrongHashRejected = $true
}
if (-not $wrongHashRejected) {
  throw "A mismatched installer hash was accepted."
}

$wrongSignerRejected = $false
try {
  & $verifier `
    -InstallerPath $signedPath `
    -ExpectedSha256 $hash `
    -ExpectedSignerSubject "CN=Unexpected Signer"
} catch {
  $wrongSignerRejected = $true
}
if (-not $wrongSignerRejected) {
  throw "A mismatched installer signer was accepted."
}

Write-Output "OK: valid signed file accepted"
Write-Output "OK: wrong SHA-256 rejected"
Write-Output "OK: wrong signer rejected"
