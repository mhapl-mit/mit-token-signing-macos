# Builds the Windows native host with Visual Studio 2022 Build Tools (no IDE needed)
# and, when WiX Toolset 3 is installed, the x86 and x64 MSI packages into dist\.
#
# Usage: powershell -ExecutionPolicy Bypass -File build\windows\build.ps1 [-BuildNumber 0] [-NoMsi] [-Sign]
#
# -Sign signs chrome-token-signing.exe and the MSI packages (Authenticode) with Azure Artifact
# Signing, account and certificate profile in build\windows\artifact-signing.json. Needs the
# Windows SDK signtool, the .NET 10 runtime (winget install Microsoft.DotNet.Runtime.10) and an Azure sign-in with the role "Artifact Signing
# Certificate Profile Signer" on the account (az login, or AZURE_TENANT_ID, AZURE_CLIENT_ID and
# AZURE_CLIENT_SECRET of a service principal). The signing client (dlib) is downloaded from
# nuget.org on the first use. Without -Sign nothing is signed, as before.
param(
    [int]$BuildNumber = 0,
    [switch]$NoMsi,
    [switch]$Sign
)
$ErrorActionPreference = "Stop"
$root = Resolve-Path "$PSScriptRoot\..\.."
Set-Location $root

$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path $vswhere)) {
    throw "Visual Studio Build Tools not found, install: winget install Microsoft.VisualStudio.2022.BuildTools"
}
$vs = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $vs) { throw "C++ build tools (VC.Tools.x86.x64) are not installed" }
$msbuild = Join-Path $vs "MSBuild\Current\Bin\MSBuild.exe"

$sdk = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\Include" | Sort-Object Name | Select-Object -Last 1 -ExpandProperty Name
$ver = @{}
Get-Content VERSION.mk | Where-Object { $_ -match '^(MAJOR|MINOR|RELEASE)_VERSION=(\d+)' } | ForEach-Object { $ver[$Matches[1]] = $Matches[2] }
$version = "$($ver.MAJOR).$($ver.MINOR).$($ver.RELEASE).$BuildNumber"
Write-Host "Building chrome-token-signing $version (SDK $sdk)"

# Azure Artifact Signing client (dlib) for signtool, pinned version from nuget.org
$dlibVersion = "1.0.151"
function Get-SignTool {
    $tool = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\bin\*\x64\signtool.exe" -ErrorAction SilentlyContinue |
        Sort-Object { $_.VersionInfo.FileBuildPart }, { $_.VersionInfo.FilePrivatePart } | Select-Object -Last 1
    if (-not $tool) { throw "signtool.exe not found, install the Windows 10/11 SDK" }
    return $tool.FullName
}
function Find-SigningDlib([string]$dir) {
    Get-ChildItem $dir -Recurse -Filter "Azure.CodeSigning.Dlib.dll" -ErrorAction SilentlyContinue |
        Where-Object { $_.Directory.Name -eq "x64" } | Select-Object -First 1
}
function Get-SigningDlib {
    $dir = Join-Path $env:LOCALAPPDATA "MIT Token Signing\artifact-signing-client\$dlibVersion"
    $dll = Find-SigningDlib $dir
    if (-not $dll) {
        New-Item -ItemType Directory -Force $dir | Out-Null
        $zip = Join-Path $dir "client.zip"
        Write-Host "Downloading Microsoft.ArtifactSigning.Client $dlibVersion from nuget.org"
        Invoke-WebRequest "https://www.nuget.org/api/v2/package/Microsoft.ArtifactSigning.Client/$dlibVersion" -OutFile $zip -UseBasicParsing
        Expand-Archive $zip $dir -Force
        Remove-Item $zip
        $dll = Find-SigningDlib $dir
        if (-not $dll) { throw "Azure.CodeSigning.Dlib.dll (x64) not found in the package" }
    }
    return $dll.FullName
}
# Signs and verifies one file, does nothing without -Sign
function Invoke-Sign([string]$file) {
    if (-not $Sign) { return }
    if (-not $script:signtool) {
        # Without the runtime the dlib makes signtool crash without any message
        if (-not (Test-Path "$env:ProgramFiles\dotnet\shared\Microsoft.NETCore.App\1[0-9].*")) {
            throw "The signing client needs the .NET 10 runtime: winget install Microsoft.DotNet.Runtime.10"
        }
        $script:signtool = Get-SignTool
        $script:dlib = Get-SigningDlib
    }
    $metadata = Join-Path $root "build\windows\artifact-signing.json"
    & $script:signtool sign /v /fd SHA256 /tr http://timestamp.acs.microsoft.com /td SHA256 `
        /dlib $script:dlib /dmdf $metadata $file
    if ($LASTEXITCODE) { throw "signtool failed for $file" }
    & $script:signtool verify /pa /q $file
    if ($LASTEXITCODE) { throw "signature of $file does not verify" }
    Write-Host "Signed $file"
}

& $msbuild host-windows\host-windows.sln /m /nologo /v:minimal `
    "/p:Configuration=Release;Platform=Win32;PlatformToolset=v143;WindowsTargetPlatformVersion=$sdk" `
    "/p:MAJOR_VERSION=$($ver.MAJOR);MINOR_VERSION=$($ver.MINOR);RELEASE_VERSION=$($ver.RELEASE);BUILD_NUMBER=$BuildNumber"
if ($LASTEXITCODE) { throw "msbuild failed" }
Write-Host "Built host-windows\Release\chrome-token-signing.exe"
# Before the MSI packages, which embed the exe
Invoke-Sign "host-windows\Release\chrome-token-signing.exe"

if ($NoMsi) { return }
$wix = if ($env:WIX) { Join-Path $env:WIX "bin" } else { $null }
if (-not $wix -or -not (Test-Path "$wix\candle.exe")) {
    Write-Host "WiX Toolset 3 not found (WIX variable), MSI skipped. Install: winget install WiXToolset.WiXToolset"
    return
}
New-Item -ItemType Directory -Force dist | Out-Null
foreach ($platform in "x86", "x64") {
    & "$wix\candle.exe" -nologo host-windows\chrome-token-signing.wxs "-dVERSION=$version" "-dPlatform=$platform" -out "dist\chrome-token-signing.$platform.wixobj"
    if ($LASTEXITCODE) { throw "candle failed" }
    & "$wix\light.exe" -nologo -out "dist\mit-token-signing_$version.$platform.msi" "dist\chrome-token-signing.$platform.wixobj" `
        -ext WixUIExtension -cultures:cs-cz "-dPlatform=$platform"
    if ($LASTEXITCODE) { throw "light failed" }
    Remove-Item "dist\chrome-token-signing.$platform.wixobj", "dist\mit-token-signing_$version.$platform.wixpdb" -ErrorAction SilentlyContinue
    Invoke-Sign "dist\mit-token-signing_$version.$platform.msi"
    Write-Host "Built dist\mit-token-signing_$version.$platform.msi"
}
