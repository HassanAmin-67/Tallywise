# Builds the signed release app.
#   .\build_apk.ps1            build only
#   .\build_apk.ps1 -Install   build, then install on the connected phone
param([switch]$Install)
Set-Location $PSScriptRoot

# Java cannot open its local sockets in this PC's shortened temp path
# (C:\Users\DELL55~1\...), so point it at a plain folder.
$sockets = 'C:/src/expense_tracker_tmp'
New-Item -ItemType Directory -Force $sockets | Out-Null
$env:JAVA_TOOL_OPTIONS = "-Djdk.net.unixdomain.tmpdir=$sockets"

flutter build apk --release
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
if ($Install) { & C:\Android\sdk\platform-tools\adb.exe -d install -r build\app\outputs\flutter-apk\app-release.apk; exit $LASTEXITCODE }
