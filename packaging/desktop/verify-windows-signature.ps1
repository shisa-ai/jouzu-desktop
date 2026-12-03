param([Parameter(Mandatory = $true, ValueFromRemainingArguments = $true)][string[]]$Files)
# A release ships only files signed by the publisher in tauri.conf.json, with a timestamp, so
# the signature outlives the short-lived Artifact Signing certificate (#211).
$ErrorActionPreference = 'Stop'
$conf = Join-Path $PSScriptRoot '../../apps/desktop/src-tauri/tauri.conf.json'
$publisher = (Get-Content -LiteralPath $conf -Raw | ConvertFrom-Json).bundle.publisher
if (-not $publisher) { throw 'tauri.conf.json names no publisher' }
foreach ($file in $Files) {
  $signature = Get-AuthenticodeSignature -LiteralPath $file
  $subject = $signature.SignerCertificate.Subject
  if ($signature.Status -ne 'Valid') { throw "Not validly signed: $file ($($signature.Status))" }
  $organization = "O=`"$publisher`"", "O=$publisher"
  if (-not ($organization | Where-Object { $subject -match "(^|, )$([regex]::Escape($_))(,|$)" })) { throw "Signed by '$subject', not '$publisher': $file" }
  if (-not $signature.TimeStamperCertificate) { throw "No timestamp: $file" }
  "signed by ${publisher}: $file"
}
