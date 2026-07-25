param(
  [Parameter(Mandatory = $true)]
  [string]$InstallerPath,
  [Parameter(Mandatory = $true)]
  [string]$ExpectedSha256,
  [Parameter(Mandatory = $true)]
  [string]$ExpectedSignerSubject,
  [switch]$RequireTimestamp
)

$ErrorActionPreference = "Stop"

if ($ExpectedSha256 -notmatch "^[a-fA-F0-9]{64}$") {
  throw "ExpectedSha256 must contain 64 hexadecimal digits."
}
$installer = (Resolve-Path -LiteralPath $InstallerPath).Path
if (-not (Test-Path -LiteralPath $installer -PathType Leaf)) {
  throw "InstallerPath must name an existing file."
}

$actualHash = (
  Get-FileHash -LiteralPath $installer -Algorithm SHA256
).Hash.ToLowerInvariant()
if (-not $actualHash.Equals(
    $ExpectedSha256.ToLowerInvariant(),
    [System.StringComparison]::Ordinal
  )) {
  throw "Installer SHA-256 does not match the trusted value."
}

$signature = Get-AuthenticodeSignature -LiteralPath $installer
if ($signature.Status -ne [System.Management.Automation.SignatureStatus]::Valid) {
  throw "Installer Authenticode signature is not valid: $($signature.Status)."
}
if ($null -eq $signature.SignerCertificate) {
  throw "Installer does not contain a signer certificate."
}
$actualSubject = $signature.SignerCertificate.Subject
if (-not $actualSubject.Equals(
    $ExpectedSignerSubject,
    [System.StringComparison]::Ordinal
  )) {
  throw "Installer signer '$actualSubject' does not match the trusted signer."
}
if ($RequireTimestamp -and $null -eq $signature.TimeStamperCertificate) {
  throw "Installer signature does not contain a trusted timestamp."
}

[pscustomobject]@{
  sha256 = $actualHash
  signer_subject = $actualSubject
  signer_thumbprint = $signature.SignerCertificate.Thumbprint
  timestamp_subject = if ($null -eq $signature.TimeStamperCertificate) {
    $null
  } else {
    $signature.TimeStamperCertificate.Subject
  }
}
