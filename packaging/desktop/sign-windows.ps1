param([Parameter(Mandatory = $true, Position = 0)][string]$File)
# Sign one file with Azure Artifact Signing and check the signature (#211). Tauri calls this for
# every binary it signs (bundle.windows.signCommand: the shell, NSIS plugins, the uninstaller
# and the installer); build-app.mjs calls it for the bundled host. windows-signing.ps1 prepares
# the tools and puts their paths in the environment.
$ErrorActionPreference = 'Stop'
$full = [IO.Path]::GetFullPath($File)
foreach ($path in @($full, $env:JOUZU_SIGN_SIGNTOOL, $env:JOUZU_SIGN_DLIB, $env:JOUZU_SIGN_METADATA)) {
  if (-not $path -or -not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing signing input: $path" }
}

# A fresh GitHub OIDC token for every file: the token behind an earlier login may have expired
# while the build ran.
$request = "$env:ACTIONS_ID_TOKEN_REQUEST_URL&audience=api://AzureADTokenExchange"
$token = (Invoke-RestMethod -Uri $request -Headers @{ Authorization = "Bearer $env:ACTIONS_ID_TOKEN_REQUEST_TOKEN" }).value
if (-not $token) { throw 'No GitHub OIDC token' }
az login --service-principal --username $env:AZURE_CLIENT_ID --tenant $env:AZURE_TENANT_ID --federated-token $token --allow-no-subscriptions --output none
if ($LASTEXITCODE) { throw 'Azure sign-in with the GitHub OIDC token failed' }

& $env:JOUZU_SIGN_SIGNTOOL sign /fd SHA256 /tr http://timestamp.acs.microsoft.com /td SHA256 /dlib $env:JOUZU_SIGN_DLIB /dmdf $env:JOUZU_SIGN_METADATA $full
if ($LASTEXITCODE) { throw "Artifact signing failed for $full (exit $LASTEXITCODE)" }
& $env:JOUZU_SIGN_SIGNTOOL verify /pa $full
if ($LASTEXITCODE) { throw "Authenticode verification failed for $full" }
"signed: $full"
