<#
.SYNOPSIS
  Builds the release artifacts: the portable zip, and (when a signing certificate is
  given) the MSIX package the Store and winget installs use.

.DESCRIPTION
  Two artifacts, two audiences:

    Portable zip  - unzip and run. No install, no trust prompts, no runtime setup.
                    This is what a user can use today.

    MSIX package  - the native Windows install (double-click, App Installer, Start menu
                    entry, automatic updates). It MUST be signed by a certificate the
                    operating system already trusts - a code-signing certificate from a
                    public CA, or the Microsoft Store's own signature after submission.
                    A self-signed certificate is for local development only: Windows
                    refuses to deploy such a package on a normal machine.

.PARAMETER Output
  Where the artifacts land. Defaults to artifacts\release inside the repository.

.PARAMETER CertificateThumbprint
  Thumbprint of a code-signing certificate in the current user's certificate store.
  Without it, only the portable zip is built.

.EXAMPLE
  .\scripts\build-release.ps1
  .\scripts\build-release.ps1 -CertificateThumbprint ABC123...
#>
[CmdletBinding()]
param(
    [string]$Output,
    [string]$CertificateThumbprint,
    [ValidateSet('x64', 'arm64')]
    [string]$Runtime = 'x64',
    [string]$WixPath,
    [string]$BalExtension
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
if (-not $Output) { $Output = Join-Path $repo 'artifacts\release' }
New-Item -ItemType Directory -Force -Path $Output | Out-Null

$dotnetCommand = Get-Command dotnet -ErrorAction SilentlyContinue
$userDotnet = Join-Path $env:USERPROFILE '.dotnet\dotnet.exe'
if ($dotnetCommand) {
    $dotnet = $dotnetCommand.Source
    $hasSdk = Test-Path (Join-Path (Split-Path $dotnet) 'sdk')
    if (-not $hasSdk -and (Test-Path $userDotnet)) {
        $dotnet = $userDotnet
    }
} elseif (Test-Path $userDotnet) {
    $dotnet = $userDotnet
} else {
    throw 'dotnet not found on PATH.'
}

Write-Host "==> Publishing $Runtime self-contained"
$publishArgs = @(
    'publish', 'src\FluentMusic\FluentMusic.csproj',
    '-c', 'Release', '-r', "win-$Runtime", '--self-contained', 'true',
    ('-p:Platform=' + $Runtime), '--nologo', '-v', 'minimal'
)
$previousErrorAction = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
try {
    & $dotnet @publishArgs
    $publishCode = $LASTEXITCODE
} finally {
    $ErrorActionPreference = $previousErrorAction
}
if ($publishCode -ne 0) { throw "publish failed ($publishCode)" }

$publish = Join-Path $repo "src\FluentMusic\bin\$Runtime\Release\net10.0-windows10.0.26100.0\win-$Runtime\publish"
if (-not (Test-Path $publish)) { throw "publish folder not found: $publish" }

$manifestPath = Join-Path $repo 'src\FluentMusic\Package.appxmanifest'
$version = ([xml](Get-Content $manifestPath -Raw)).Package.Identity.Version
$zip = Join-Path $Output "FluentMusic-$version-win-$Runtime-portable.zip"
Write-Host "==> Packaging $zip"
Add-Type -AssemblyName System.IO.Compression.FileSystem
if (Test-Path $zip) { Remove-Item $zip -Force }
[System.IO.Compression.ZipFile]::CreateFromDirectory($publish, $zip, [System.IO.Compression.CompressionLevel]::Optimal, $false)
Write-Host ("    {0:N1} MB" -f ((Get-Item $zip).Length / 1MB))

if ($CertificateThumbprint) {
    Write-Host "==> Packaging the MSIX (signed with $CertificateThumbprint)"
    $msixArgs = @(
        'publish', 'src\FluentMusic\FluentMusic.csproj',
        '-c', 'Release', '-r', "win-$Runtime", '--self-contained', 'true',
        ('-p:Platform=' + $Runtime), '--nologo', '-v', 'minimal',
        '-p:EnableMsixTooling=true',
        '-p:WindowsPackageType=MSIX',
        '-p:PublishAppxPackage=true',
        '-p:AppxPackageSigningEnabled=true',
        "-p:PackageCertificateThumbprint=$CertificateThumbprint",
        '-p:AppxBundle=Never',
        "-p:AppxPackageDir=$(Join-Path $Output 'msix')\"
    )
    $previousErrorAction = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & $dotnet @msixArgs
        $msixCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousErrorAction
    }
    if ($msixCode -ne 0) { throw "MSIX packaging failed ($msixCode)" }
    Write-Host "    $Output\msix"
} else {
    Write-Host "==> No certificate given: skipping the MSIX. Pass -CertificateThumbprint to build it."
}

# The MSI needs no certificate: Windows Installer installs an unsigned package
# without complaint. It is the installer people can use today.
if ($WixPath) {
    if (-not (Test-Path $WixPath)) { throw "wix.exe not found: $WixPath" }
    $wix = Get-Command $WixPath -ErrorAction Stop
} else {
    $wix = Get-Command wix -ErrorAction SilentlyContinue
    if (-not $wix -and (Test-Path 'F:\Tools\fluentmusic\wix\wix.exe')) { $wix = Get-Command 'F:\Tools\fluentmusic\wix\wix.exe' }
}
if ($wix) {
    Write-Host '==> Packaging the MSI'
    $msi = Join-Path $Output "msi\FluentMusic-$version-win-$Runtime.msi"
    New-Item -ItemType Directory -Force -Path (Split-Path $msi) | Out-Null
    $previousErrorAction = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & $wix.Source build (Join-Path $repo 'installer\FluentMusic.wxs') -arch $Runtime `
            "-d" "PublishDir=$publish" "-d" "ProductVersion=$version" -o $msi
        $msiCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousErrorAction
    }
    if ($msiCode -ne 0) { throw "MSI packaging failed ($msiCode)" }

    Write-Host '==> Packaging the setup.exe bundle'
    $setup = Join-Path $Output "setup\FluentMusic-$version-win-$Runtime-setup.exe"
    New-Item -ItemType Directory -Force -Path (Split-Path $setup) | Out-Null
    if (Test-Path $setup) { Remove-Item $setup -Force }
    $bundleArgs = @(
        'build', (Join-Path $repo 'installer\Bundle.wxs'),
        '-arch', $Runtime,
        '-d', "MsiPath=$msi",
        '-d', "ProductVersion=$version",
        '-o', $setup
    )
    if ($BalExtension) {
        if (-not (Test-Path $BalExtension)) { throw "Bootstrapper extension not found: $BalExtension" }
        $bundleArgs += @('-ext', (Resolve-Path $BalExtension).Path)
    } else {
        $bundleArgs += @('-ext', 'WixToolset.BootstrapperApplications.wixext')
    }
    $previousErrorAction = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & $wix.Source @bundleArgs
        $bundleCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousErrorAction
    }
    if ($bundleCode -ne 0) { throw "setup.exe packaging failed ($bundleCode). Install the bootstrapper extension or pass -BalExtension <path to WixToolset.BootstrapperApplications.wixext.dll>." }
    Write-Host ("    {0}  ({1:N1} MB)" -f $setup, ((Get-Item $setup).Length / 1MB))
} else {
    Write-Host '==> WiX not found: skipping the MSI and setup.exe. Install it with: dotnet tool install --tool-path <path> wix --version 5.0.2'
}

Write-Host ''
Write-Host 'Artifacts:'
Get-ChildItem $Output -Recurse -File | Where-Object { $_.Extension -in '.zip', '.msix', '.msi', '.exe' } |
    ForEach-Object { '    {0}  ({1:N1} MB)' -f $_.FullName, ($_.Length / 1MB) }
