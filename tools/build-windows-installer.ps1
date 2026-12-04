param(
  [string]$OutputDirectory = "dist"
)

$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$source = Join-Path $repoRoot "build\windows\x64\runner\Release"
$bundle = Join-Path $env:RUNNER_TEMP "VelocearInstallerBundle"
$output = Join-Path $repoRoot $OutputDirectory
$script = Join-Path $repoRoot "packaging\windows\Velocear.nsi"
$notice = Join-Path $repoRoot "packaging\windows\NSIS-NOTICE.txt"

if (-not (Test-Path (Join-Path $source "velocear.exe"))) {
  throw "Flutter Windows release output is missing at $source. Build it before packaging."
}

$versionLine = Select-String -Path (Join-Path $repoRoot "pubspec.yaml") -Pattern '^version:\s+(\d+\.\d+\.\d+)\+(\d+)\s*$'
if (-not $versionLine) { throw "Could not read the app version from pubspec.yaml." }
$version = $versionLine.Matches[0].Groups[1].Value

if (Test-Path $bundle) { Remove-Item -LiteralPath $bundle -Recurse -Force }
New-Item -ItemType Directory -Path $bundle, $output | Out-Null
Copy-Item (Join-Path $source "*") $bundle -Recurse -Force

$vswhere = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path $vswhere)) { throw "Visual Studio's vswhere.exe is unavailable on this Windows runner." }
$visualStudio = & $vswhere -latest -products "*" -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if ($LASTEXITCODE -ne 0 -or -not $visualStudio) { throw "The Visual C++ build tools were not found." }
$redistRoot = Join-Path $visualStudio "VC\Redist\MSVC"
$redistVersion = Get-ChildItem $redistRoot -Directory |
  Where-Object { $_.Name -match '^\d+(?:\.\d+){2,3}$' } |
  Sort-Object { [version]$_.Name } -Descending |
  Select-Object -First 1
if (-not $redistVersion) { throw "The Visual C++ redistributable files were not found." }
$runtime = Get-ChildItem (Join-Path $redistVersion.FullName "x64") -Directory |
  Where-Object Name -Like "Microsoft.VC*.CRT" |
  Select-Object -First 1
if (-not $runtime) { throw "The x64 Visual C++ runtime DLL directory is missing." }
Copy-Item (Join-Path $runtime.FullName "*.dll") $bundle -Force

$requiredFiles = @(
  "velocear.exe",
  "flutter_windows.dll",
  "data\app.so",
  "data\flutter_assets",
  "msvcp140.dll",
  "vcruntime140.dll",
  "vcruntime140_1.dll"
)
foreach ($file in $requiredFiles) {
  if (-not (Test-Path (Join-Path $bundle $file))) { throw "The Windows app bundle is missing $file." }
}

$licenses = Join-Path $bundle "licenses"
New-Item -ItemType Directory -Path $licenses -Force | Out-Null
Copy-Item $notice (Join-Path $licenses "NSIS-NOTICE.txt") -Force
Copy-Item (Join-Path $repoRoot "LICENSE") (Join-Path $bundle "LICENSE") -Force
Copy-Item (Join-Path $repoRoot "THIRD_PARTY_NOTICES.md") (Join-Path $bundle "THIRD_PARTY_NOTICES.md") -Force

# Delete only packaged files, even if the install directory contains other data.
$manifest = Join-Path $env:RUNNER_TEMP "VelocearUninstall.nsh"
$uninstallCommands = foreach ($entry in (Get-ChildItem -LiteralPath $bundle -Recurse -File -Force)) {
  $relativePath = [IO.Path]::GetRelativePath($bundle, $entry.FullName).Replace('$', '$$')
  'Delete "$INSTDIR\{0}"' -f $relativePath
}
$directories = Get-ChildItem -LiteralPath $bundle -Recurse -Directory -Force |
  Sort-Object { $_.FullName.Length } -Descending
$uninstallCommands += foreach ($entry in $directories) {
  $relativePath = [IO.Path]::GetRelativePath($bundle, $entry.FullName).Replace('$', '$$')
  'RMDir "$INSTDIR\{0}"' -f $relativePath
}
Set-Content -LiteralPath $manifest -Value $uninstallCommands -Encoding utf8BOM

function Test-AppStarts([string]$Executable, [string]$WorkingDirectory) {
  $app = Start-Process -FilePath $Executable -WorkingDirectory $WorkingDirectory -PassThru
  try {
    Start-Sleep -Seconds 8
    $app.Refresh()
    if ($app.HasExited) { throw "Velocear exited on startup with code $($app.ExitCode)." }
    Write-Host "Velocear started. Main window handle: $($app.MainWindowHandle)."
  } finally {
    if (-not $app.HasExited) { Stop-Process -Id $app.Id -Force }
  }
}

Test-AppStarts (Join-Path $bundle "velocear.exe") $bundle

$compilerPath = @(
  (Join-Path ${env:ProgramFiles(x86)} "NSIS\makensis.exe"),
  (Join-Path $env:ProgramFiles "NSIS\makensis.exe")
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $compilerPath) {
  $compilerCommand = Get-Command "makensis.exe" -ErrorAction Stop
  $compilerPath = $compilerCommand.Source
}
& $compilerPath "/WX" "/V2" "/DAPP_VERSION=$version" "/DBUNDLE_DIR=$bundle" "/DOUTPUT_DIR=$output" "/DREPO_ROOT=$repoRoot" "/DUNINSTALL_MANIFEST=$manifest" $script
if ($LASTEXITCODE -ne 0) { throw "NSIS failed to compile the Windows installer (exit $LASTEXITCODE)." }

$installer = Join-Path $output "Velocear-Setup.exe"
if (-not (Test-Path $installer)) { throw "NSIS did not create $installer." }

$testInstall = Join-Path $env:RUNNER_TEMP "VelocearInstallSmoke"
$install = Start-Process -FilePath $installer -ArgumentList @("/S", "/D=$testInstall") -Wait -PassThru
if ($install.ExitCode -ne 0) { throw "Silent installer test failed with exit code $($install.ExitCode)." }

$installedExe = Join-Path $testInstall "velocear.exe"
$registryKey = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Velocear"
$programs = [Environment]::GetFolderPath([Environment+SpecialFolder]::Programs)
$desktop = [Environment]::GetFolderPath([Environment+SpecialFolder]::Desktop)
$menuShortcut = Join-Path $programs "Velocear\Velocear.lnk"
$desktopShortcut = Join-Path $desktop "Velocear.lnk"
foreach ($path in @($installedExe, $menuShortcut, $desktopShortcut)) {
  if (-not (Test-Path $path)) { throw "Installer verification failed; expected $path." }
}
if (-not (Test-Path $registryKey)) { throw "Velocear is missing from the current user's installed-apps list." }

Test-AppStarts $installedExe $testInstall

$testDataDirectory = Join-Path $env:LOCALAPPDATA "Velocear"
$testDataMarker = Join-Path $testDataDirectory "installer-uninstall-preserves-user-data.test"
New-Item -ItemType Directory -Path $testDataDirectory -Force | Out-Null
Set-Content -Path $testDataMarker -Value "keep" -NoNewline
$unrelatedFile = Join-Path $testInstall "unrelated-user-file.test"
Set-Content -LiteralPath $unrelatedFile -Value "keep" -NoNewline
$uninstaller = Start-Process -FilePath (Join-Path $testInstall "Uninstall.exe") -ArgumentList "/S" -Wait -PassThru
if ($uninstaller.ExitCode -ne 0) { throw "Silent uninstaller test failed with exit code $($uninstaller.ExitCode)." }
foreach ($path in @($menuShortcut, $desktopShortcut, $registryKey, $testDataMarker)) {
  if (-not (Test-Path $path)) {
    if ($path -eq $testDataMarker) { throw "Uninstall removed the separate user-data test marker." }
    continue
  }
  if ($path -ne $testDataMarker) { throw "Uninstall did not remove $path." }
}
if ((Get-Content -LiteralPath $unrelatedFile -Raw) -ne "keep") {
  throw "Uninstall changed an unrelated file in the install directory."
}
Remove-Item -LiteralPath $unrelatedFile
if (Get-ChildItem -LiteralPath $testInstall -Force | Select-Object -First 1) {
  throw "Uninstall left files from the Velocear bundle in the install directory."
}
Remove-Item -LiteralPath $testInstall
Remove-Item -LiteralPath $testDataMarker -Force
if (-not (Get-ChildItem $testDataDirectory -Force | Select-Object -First 1)) {
  Remove-Item -LiteralPath $testDataDirectory -Force
}
if (-not (Test-Path $installer)) { throw "The verified installer disappeared after uninstall testing." }
Write-Host "Built and verified $installer (version $version)."
