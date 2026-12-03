# Make Authenticode signing with Azure Artifact Signing available to `tauri build` on a Windows
# release runner (#211). Release packages are always signed: missing configuration fails the
# build instead of shipping an unsigned installer. Local and pull request builds stay unsigned.
#
# Needs (environment desktop-release, variables): AZURE_CLIENT_ID, AZURE_TENANT_ID,
# AZURE_SUBSCRIPTION_ID for the Desktop signing application, which signs through GitHub OIDC
# (the job needs `id-token: write`); no client secret exists. The account and certificate
# profile are in windows-signing.json.
# Writes JOUZU_SIGN_SIGNTOOL, JOUZU_SIGN_DLIB, JOUZU_SIGN_METADATA and JOUZU_WINDOWS_SIGN (the
# per-file signing script) to $GITHUB_ENV. The build passes JOUZU_WINDOWS_SIGN to Tauri as
# bundle.windows.signCommand, and build-app.mjs signs the bundled host with it.
$ErrorActionPreference = 'Stop'

foreach ($name in 'AZURE_CLIENT_ID', 'AZURE_TENANT_ID', 'AZURE_SUBSCRIPTION_ID', 'ACTIONS_ID_TOKEN_REQUEST_URL', 'ACTIONS_ID_TOKEN_REQUEST_TOKEN') {
  if (-not [Environment]::GetEnvironmentVariable($name)) {
    throw "$name is not set; Windows packages are only built signed (the job needs the desktop-release variables and id-token: write)."
  }
}
$config = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'windows-signing.json') -Raw | ConvertFrom-Json

$tools = Join-Path $env:RUNNER_TEMP 'windows-signing'
New-Item -ItemType Directory -Force $tools | Out-Null

# signtool from the newest Windows SDK on the runner image.
$signTool = Get-ChildItem -Path "${env:ProgramFiles(x86)}\Windows Kits\10\bin\*\x64\signtool.exe" -ErrorAction SilentlyContinue |
  Sort-Object { [version]$_.Directory.Parent.Name } -Descending | Select-Object -First 1 -ExpandProperty FullName
if (-not $signTool) { throw 'signtool.exe was not found in the Windows SDK' }

# The Artifact Signing client (signtool dlib), pinned in windows-signing.json.
$nuget = Join-Path $tools 'nuget.exe'
Invoke-WebRequest -Uri 'https://dist.nuget.org/win-x86-commandline/latest/nuget.exe' -OutFile $nuget
& $nuget install Microsoft.ArtifactSigning.Client -Version $config.client -OutputDirectory $tools -NonInteractive
if ($LASTEXITCODE) { throw 'Cannot install the Artifact Signing client' }
$dlib = Get-ChildItem -Path $tools -Recurse -Filter 'Azure.CodeSigning.Dlib.dll' |
  Where-Object { $_.Directory.Name -eq 'x64' } | Select-Object -First 1 -ExpandProperty FullName
if (-not $dlib) { throw 'Azure.CodeSigning.Dlib.dll was not found in the Artifact Signing client' }

# Only the Azure CLI credential: sign-windows.ps1 signs the CLI in with a fresh GitHub OIDC token
# before every file, so a long build never signs with an expired login.
$metadata = Join-Path $tools 'metadata.json'
@{
  Endpoint = $config.endpoint
  CodeSigningAccountName = $config.account
  CertificateProfileName = $config.profile
  ExcludeCredentials = @('EnvironmentCredential', 'WorkloadIdentityCredential', 'ManagedIdentityCredential', 'SharedTokenCacheCredential',
    'VisualStudioCredential', 'VisualStudioCodeCredential', 'AzurePowerShellCredential', 'AzureDeveloperCliCredential', 'InteractiveBrowserCredential')
} | ConvertTo-Json | Set-Content -LiteralPath $metadata -Encoding utf8NoBOM

"signtool: $signTool"
"dlib: $dlib"
"JOUZU_SIGN_SIGNTOOL=$signTool" | Add-Content -LiteralPath $env:GITHUB_ENV
"JOUZU_SIGN_DLIB=$dlib" | Add-Content -LiteralPath $env:GITHUB_ENV
"JOUZU_SIGN_METADATA=$metadata" | Add-Content -LiteralPath $env:GITHUB_ENV
"JOUZU_WINDOWS_SIGN=$(Join-Path $PSScriptRoot 'sign-windows.ps1')" | Add-Content -LiteralPath $env:GITHUB_ENV
