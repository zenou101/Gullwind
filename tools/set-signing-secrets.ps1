# Run this yourself if you want GitHub to build signed releases automatically.
# It copies your release key and its password into the repository's encrypted
# Actions secrets. Nothing is printed.
$dir = Join-Path $env:USERPROFILE 'FishMate-signing'
$repo = 'zenou101/FishMate'
$key = [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $dir 'fishmate-release.keystore')))
$key | gh secret set KEYSTORE_BASE64 --repo $repo
(Get-Content (Join-Path $dir 'password.txt') -Raw).Trim() | gh secret set KEYSTORE_PASSWORD --repo $repo
