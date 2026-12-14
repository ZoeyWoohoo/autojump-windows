[CmdletBinding()]
param(
    [string]$RepositoryUrl,
    [switch]$UseExistingDist,
    [string]$ReleaseTag
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$dist = Join-Path $root 'dist'
$release = Join-Path $dist 'release'

function Write-Utf8File {
    param([string]$Path, [string]$Content)
    [IO.File]::WriteAllText($Path, $Content.Replace("`r`n", "`n") + "`n", [Text.UTF8Encoding]::new($false))
}

$cargo = [IO.File]::ReadAllText((Join-Path $root 'Cargo.toml'))
$packageTable = [regex]::Match($cargo, '(?ms)^\[package\]\s*\r?\n(?<body>.*?)(?=^\[|\z)')
$versionMatch = [regex]::Match($packageTable.Groups['body'].Value, '(?m)^version\s*=\s*"(?<version>[^"\r\n]+)"\s*(?:#.*)?$')
$version = $versionMatch.Groups['version'].Value
if (-not $packageTable.Success -or -not $versionMatch.Success -or
    $version -cnotmatch '\A(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\z') {
    throw 'Cargo.toml must contain a stable package version in major.minor.patch format.'
}
if (-not $PSBoundParameters.ContainsKey('ReleaseTag')) { $ReleaseTag = "v$version" }
if ($ReleaseTag -cnotmatch ('\Av?' + [regex]::Escape($version) + '\z')) {
    throw "Release tag must be $version or v$version, matching Cargo.toml."
}

$online = $PSBoundParameters.ContainsKey('RepositoryUrl')
$owner = $null
$repository = $null
if ($online) {
    # Validate raw URLs so normalization cannot hide unsafe input.
    if ([string]::IsNullOrEmpty($RepositoryUrl) -or $RepositoryUrl -match '[\p{C}\s]') {
        throw 'RepositoryUrl must be an explicit HTTPS GitHub owner/repository URL.'
    }
    $RepositoryUrl = $RepositoryUrl.TrimEnd('/')
    $urlMatch = [regex]::Match($RepositoryUrl,
        '\Ahttps://github\.com/(?<owner>[A-Za-z0-9](?:[A-Za-z0-9]|-(?=[A-Za-z0-9])){0,38})/(?<repo>[A-Za-z0-9_.-]{1,104})\z',
        [Text.RegularExpressions.RegexOptions]::IgnoreCase)
    if (-not $urlMatch.Success) { throw 'RepositoryUrl must be https://github.com/<valid-owner>/<valid-repository>.' }
    $owner = $urlMatch.Groups['owner'].Value
    $repository = $urlMatch.Groups['repo'].Value
    if ($repository.EndsWith('.git', [StringComparison]::OrdinalIgnoreCase)) {
        $repository = $repository.Substring(0, $repository.Length - 4)
    }
    if ($repository.Length -lt 1 -or $repository.Length -gt 100 -or $repository -in @('.', '..')) {
        throw 'RepositoryUrl contains an invalid GitHub repository name.'
    }
    $RepositoryUrl = "https://github.com/$owner/$repository"
}

foreach ($name in @('README.md', 'README.zh-CN.md')) {
    if (-not [IO.File]::Exists((Join-Path $root $name))) { throw "Required release document is missing: $name" }
}
if (-not $UseExistingDist) {
    & (Join-Path $PSScriptRoot 'build.ps1') -Destination $dist | Out-Host
}
$bundleFiles = @('autojump-windows.exe', 'autojump-windows-init.ps1', 'install.ps1', 'LICENSE', 'NOTICE', 'README.md', 'README.zh-CN.md')
$inputs = @{}
foreach ($name in $bundleFiles) {
    $source = if ($name.StartsWith('README.')) { Join-Path $root $name } else { Join-Path $dist $name }
    if (-not [IO.File]::Exists($source) -or (Get-Item -LiteralPath $source).Length -eq 0) {
        throw "Required non-empty package input is missing: $source"
    }
    $inputs[$name] = $source
}

$stream = [IO.File]::OpenRead($inputs['autojump-windows.exe'])
$reader = [IO.BinaryReader]::new($stream)
try {
    if ($stream.Length -lt 64 -or $reader.ReadUInt16() -ne 0x5a4d) { throw 'Executable is not a Windows PE image.' }
    $stream.Position = 0x3c
    $peOffset = $reader.ReadUInt32()
    if ($peOffset -gt $stream.Length - 6) { throw 'Executable PE header is invalid.' }
    $stream.Position = $peOffset
    if ($reader.ReadUInt32() -ne 0x00004550 -or $reader.ReadUInt16() -ne 0x8664) {
        throw 'Executable must be a Windows x64 PE image.'
    }
} finally {
    $reader.Dispose()
}
$reportedVersion = @(& $inputs['autojump-windows.exe'] --version)
if ($LASTEXITCODE -ne 0 -or ($reportedVersion -join "`n") -cne "autojump-windows $version") {
    throw 'Executable version does not match Cargo.toml; rebuild dist.'
}
$tokens = $null
$parseErrors = $null
[void][Management.Automation.Language.Parser]::ParseFile($inputs['autojump-windows-init.ps1'], [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw 'PowerShell integration has syntax errors.' }

[void][IO.Directory]::CreateDirectory($release)
$stage = Join-Path $release ('.autojump-package-' + [guid]::NewGuid().ToString('N'))
$exeName = "autojump-windows-$version-windows-x64.exe"
$zipName = "autojump-windows-$version-windows-x64.zip"
$manifestZipName = "autojump-windows-$version-manifests.zip"
$scoopName = 'autojump-windows.json'
$manifestDirectory = Join-Path $release "packaging-$version"
$assets = [Collections.Generic.List[string]]::new()
try {
    $bundle = Join-Path $stage 'bundle'
    [void][IO.Directory]::CreateDirectory($bundle)
    foreach ($name in $bundleFiles) { [IO.File]::Copy($inputs[$name], (Join-Path $bundle $name)) }
    $exePath = Join-Path $release $exeName
    $zipPath = Join-Path $release $zipName
    [IO.File]::Copy($inputs['autojump-windows.exe'], $exePath, $true)
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $stagedZip = Join-Path $stage $zipName
    [IO.Compression.ZipFile]::CreateFromDirectory($bundle, $stagedZip)
    [IO.File]::Copy($stagedZip, $zipPath, $true)
    $assets.Add($exeName)
    $assets.Add($zipName)
    $zipHash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()

    if ([IO.Directory]::Exists($manifestDirectory)) { [IO.Directory]::Delete($manifestDirectory, $true) }
    foreach ($name in @($manifestZipName, $scoopName)) {
        $path = Join-Path $release $name
        if ([IO.File]::Exists($path)) { [IO.File]::Delete($path) }
    }
    if ($online) {
        $identifier = "$owner.autojump-windows"
        $downloadBase = "$RepositoryUrl/releases/download/$ReleaseTag"
        $zipUrl = "$downloadBase/$zipName"
        $winget = Join-Path $manifestDirectory "winget/$identifier/$version"
        $chocolatey = Join-Path $manifestDirectory 'chocolatey'
        $tools = Join-Path $chocolatey 'tools'
        [void][IO.Directory]::CreateDirectory($winget)
        [void][IO.Directory]::CreateDirectory($tools)
        Write-Utf8File (Join-Path $winget "$identifier.yaml") @"
# yaml-language-server: `$schema=https://aka.ms/winget-manifest.version.1.9.0.schema.json
PackageIdentifier: '$identifier'
PackageVersion: '$version'
DefaultLocale: en-US
ManifestType: version
ManifestVersion: 1.9.0
"@
        Write-Utf8File (Join-Path $winget "$identifier.installer.yaml") @"
# yaml-language-server: `$schema=https://aka.ms/winget-manifest.installer.1.9.0.schema.json
PackageIdentifier: '$identifier'
PackageVersion: '$version'
InstallerType: zip
NestedInstallerType: portable
ArchiveBinariesDependOnPath: true
NestedInstallerFiles:
- RelativeFilePath: autojump-windows.exe
Commands:
- autojump-windows
Installers:
- Architecture: x64
  InstallerUrl: '$zipUrl'
  InstallerSha256: $zipHash
ManifestType: installer
ManifestVersion: 1.9.0
"@
        Write-Utf8File (Join-Path $winget "$identifier.locale.en-US.yaml") @"
# yaml-language-server: `$schema=https://aka.ms/winget-manifest.defaultLocale.1.9.0.schema.json
PackageIdentifier: '$identifier'
PackageVersion: '$version'
PackageLocale: en-US
Publisher: '$owner'
PublisherUrl: 'https://github.com/$owner'
PackageName: autojump-windows
PackageUrl: '$RepositoryUrl'
License: GPL-3.0-or-later
LicenseUrl: '$RepositoryUrl/blob/$ReleaseTag/LICENSE'
ShortDescription: Low-latency directory jumping for Windows PowerShell 5.1 and PowerShell 7
ManifestType: defaultLocale
ManifestVersion: 1.9.0
"@
        $scoop = [ordered]@{
            version = $version
            description = 'Low-latency directory jumping for Windows PowerShell 5.1 and PowerShell 7'
            homepage = $RepositoryUrl
            license = 'GPL-3.0-or-later'
            architecture = [ordered]@{ '64bit' = [ordered]@{ url = $zipUrl; hash = $zipHash } }
            bin = 'autojump-windows.exe'
            env_add_path = '.'
        } | ConvertTo-Json -Depth 6
        Write-Utf8File (Join-Path $release $scoopName) $scoop
        Write-Utf8File (Join-Path $manifestDirectory 'scoop.json') $scoop
        Write-Utf8File (Join-Path $chocolatey 'autojump-windows.nuspec') @"
<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://schemas.microsoft.com/packaging/2015/06/nuspec.xsd">
  <metadata>
    <id>autojump-windows</id>
    <version>$version</version>
    <title>autojump-windows</title>
    <authors>$owner</authors>
    <owners>$owner</owners>
    <projectUrl>$RepositoryUrl</projectUrl>
    <packageSourceUrl>$RepositoryUrl</packageSourceUrl>
    <licenseUrl>$RepositoryUrl/blob/$ReleaseTag/LICENSE</licenseUrl>
    <requireLicenseAcceptance>false</requireLicenseAcceptance>
    <description>A Rust-powered autojump alternative for Windows PowerShell 5.1 and PowerShell 7. Low-overhead startup with a static integration script; enable it with one profile line.</description>
    <tags>autojump windows powershell portable</tags>
    <dependencies>
      <dependency id="chocolatey" version="[2.3.0,)" />
    </dependencies>
  </metadata>
  <files>
    <file src="tools\**" target="tools" />
  </files>
</package>
"@
        $installTemplate = @'
$ErrorActionPreference = 'Stop'
if (-not [Environment]::Is64BitOperatingSystem) { throw 'autojump-windows requires 64-bit Windows.' }
$archive = [IO.Path]::Combine($PSScriptRoot, '__ZIP_NAME__')
$downloadArgs = @{
    PackageName = 'autojump-windows'
    FileFullPath = $archive
    Url = '__ZIP_URL__'
    Url64bit = '__ZIP_URL__'
    Checksum = '__ZIP_HASH__'
    ChecksumType = 'sha256'
    Checksum64 = '__ZIP_HASH__'
    ChecksumType64 = 'sha256'
}
$null = Get-ChocolateyWebFile @downloadArgs
Get-ChocolateyUnzip -FileFullPath $archive -Destination $PSScriptRoot -PackageName 'autojump-windows'
Install-ChocolateyPath -PathToInstall $PSScriptRoot -PathType 'User'
'@
        Write-Utf8File (Join-Path $tools 'chocolateyinstall.ps1') ($installTemplate.Replace('__ZIP_URL__', $zipUrl).Replace('__ZIP_HASH__', $zipHash).Replace('__ZIP_NAME__', $zipName))
        Write-Utf8File (Join-Path $tools 'chocolateyuninstall.ps1') @'
$ErrorActionPreference = 'Stop'
Uninstall-ChocolateyPath -PathToUninstall $PSScriptRoot -PathType 'User'
'@
        foreach ($name in @('LICENSE', 'NOTICE')) { [IO.File]::Copy($inputs[$name], (Join-Path $tools $name)) }
        $archive = Join-Path $stage $manifestZipName
        [IO.Compression.ZipFile]::CreateFromDirectory($manifestDirectory, $archive)
        [IO.File]::Copy($archive, (Join-Path $release $manifestZipName), $true)
        $assets.Add($manifestZipName)
        $assets.Add($scoopName)
        Write-Output "Generated WinGet, Scoop, and Chocolatey specifications for $RepositoryUrl (no remote publication)."
        if ($null -eq (Get-Command choco -CommandType Application -ErrorAction SilentlyContinue)) {
            Write-Output 'Chocolatey is not installed: kept the nuspec/tools; no .nupkg was generated and nothing was installed.'
        } else {
            Write-Output "Chocolatey specification ready: run choco pack from $chocolatey to create a real .nupkg (the release workflow does this)."
        }
    } else {
        Write-Output 'No RepositoryUrl supplied: local packages only; online manifests and .nupkg are not generated.'
    }
    $sums = foreach ($name in ($assets | Sort-Object)) {
        $hash = (Get-FileHash -LiteralPath (Join-Path $release $name) -Algorithm SHA256).Hash.ToLowerInvariant()
        "$hash  $name"
    }
    Write-Utf8File (Join-Path $release 'SHA256SUMS') ($sums -join "`n")
    Write-Output "Generated release assets for $version in $release"
} finally {
    if ([IO.Directory]::Exists($stage)) { [IO.Directory]::Delete($stage, $true) }
}
