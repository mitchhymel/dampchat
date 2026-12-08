# Deploys Sygnal (dampchat's Matrix push gateway) to Cloud Run in your
# Firebase project. Run from this folder in PowerShell, signed in with
# `gcloud auth login`. Safe to re-run: it updates the secrets and service.
#
#   .\deploy-cloud-run.ps1 -ProjectId my-firebase-project `
#       -KeyFile C:\path\outside\repo\firebase-service-account.json `
#       -ApnsKeyFile C:\path\outside\repo\AuthKey_ABC123DEFG.p8 `
#       -ApnsKeyId ABC123DEFG -TeamId 1A2B3C4D5E
#
# The -Apns* and -TeamId parameters (Apple Developer › Keys, a key with
# Apple Push Notifications service) turn on iOS push straight to Apple.
# Without them the iOS APNs app is left out of the config.
#
# Needs billing (Blaze plan) on the project; Sygnal at dampchat's volume
# stays well inside Cloud Run's free tier.
param(
  [Parameter(Mandatory = $true)][string]$ProjectId,
  [Parameter(Mandatory = $true)][string]$KeyFile,
  [string]$ApnsKeyFile,
  [string]$ApnsKeyId,
  [string]$TeamId,
  [string]$Region = "us-west1",
  [string]$Service = "sygnal"
)
$ErrorActionPreference = "Stop"

gcloud config set project $ProjectId
gcloud services enable run.googleapis.com secretmanager.googleapis.com

# Config with the project id filled in, stored as a secret so it can be
# mounted as a file.
$config = (Get-Content -Raw "$PSScriptRoot\sygnal.yaml") -creplace "PROJECT_ID", $ProjectId
$apns = [bool]$ApnsKeyFile
if ($apns) {
  if (-not $ApnsKeyId -or -not $TeamId) { throw "-ApnsKeyFile also needs -ApnsKeyId and -TeamId" }
  $config = $config -creplace "APNS_KEY_ID", $ApnsKeyId -creplace "APPLE_TEAM_ID", $TeamId
} else {
  Write-Warning "No -ApnsKeyFile: iOS push straight to Apple stays off."
  $config = $config -replace "(?s)  # BEGIN APNS.*?  # END APNS\r?\n", ""
}
$tmp = New-TemporaryFile
Set-Content -Path $tmp -Value $config -NoNewline

function Set-Secret($name, $file) {
  # Lists instead of describing, so a missing secret isn't an error under
  # $ErrorActionPreference = "Stop".
  $existing = gcloud secrets list --filter="name~/secrets/$name$" --format="value(name)"
  if (-not $existing) {
    gcloud secrets create $name --replication-policy=automatic --data-file=$file
  } else {
    gcloud secrets versions add $name --data-file=$file
  }
}
Set-Secret "sygnal-firebase-key" $KeyFile
Set-Secret "sygnal-config" $tmp
Remove-Item $tmp
$secrets = @("sygnal-firebase-key", "sygnal-config")
$mounts = "/secrets/firebase-service-account.json=sygnal-firebase-key:latest,/config/sygnal.yaml=sygnal-config:latest"
if ($apns) {
  Set-Secret "sygnal-apns-key" $ApnsKeyFile
  $secrets += "sygnal-apns-key"
  # Each secret file needs its own folder on Cloud Run.
  $mounts += ",/apns/apns-key.p8=sygnal-apns-key:latest"
}

# Let Cloud Run's runtime service account read the secrets.
$number = gcloud projects describe $ProjectId --format="value(projectNumber)"
$runner = "$number-compute@developer.gserviceaccount.com"
foreach ($s in $secrets) {
  gcloud secrets add-iam-policy-binding $s `
    --member="serviceAccount:$runner" --role="roles/secretmanager.secretAccessor" | Out-Null
}

gcloud run deploy $Service `
  --image=docker.io/matrixdotorg/sygnal:latest `
  --region=$Region `
  --port=5000 `
  --allow-unauthenticated `
  --min-instances=0 --max-instances=2 --memory=512Mi `
  --set-env-vars=SYGNAL_CONF=/config/sygnal.yaml `
  --set-secrets="$mounts"

$url = gcloud run services describe $Service --region=$Region --format="value(status.url)"
Write-Host ""
Write-Host "Push gateway URL for the app:"
Write-Host "  $url/_matrix/push/v1/notify"
Write-Host "Build with: flutter run --dart-define=PUSH_GATEWAY_URL=$url/_matrix/push/v1/notify"
