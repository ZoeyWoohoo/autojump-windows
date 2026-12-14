param(
    [string]$ExecutablePath = "$PSScriptRoot\..\target\release\autojump-windows.exe",
    [switch]$ValidateWinGet
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$ExecutablePath = [IO.Path]::GetFullPath($ExecutablePath)
if (-not [IO.File]::Exists($ExecutablePath)) { throw "Build the release executable before running packaging tests: $ExecutablePath" }
$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ('autojump-packaging-tests-' + [guid]::NewGuid().ToString('N'))
$script:assertions = 0
$mockState = @{ Calls = 0; Arguments = $null; DownloadCalls = 0; DownloadArguments = $null; FailDownload = $false; InstallPathArguments = $null; UninstallPathArguments = $null; Events = [Collections.Generic.List[string]]::new() }

function Assert-True {
    param([bool]$Condition, [string]$Message)
    $script:assertions++
    if (-not $Condition) { throw "Assertion failed: $Message" }
}
function Assert-Equal {
    param($Expected, $Actual, [string]$Message)
    $script:assertions++
    if ($Expected -cne $Actual) { throw "Assertion failed: $Message; expected <$Expected>, actual <$Actual>" }
}
function Assert-Throws {
    param([scriptblock]$Action, [string]$ExpectedMessage)
    $script:assertions++
    try { & $Action | Out-Null } catch {
        if ($_.Exception.Message -notlike "*$ExpectedMessage*") { throw "Unexpected error: $($_.Exception.Message)" }
        return
    }
    throw "Expected failure containing: $ExpectedMessage"
}
function Write-TestFile {
    param([string]$Path, [string]$Content)
    [IO.File]::WriteAllText($Path, $Content, [Text.UTF8Encoding]::new($false))
}
function Assert-Syntax {
    param([string]$Path)
    $tokens = $null
    $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors)
    Assert-Equal 0 $errors.Count "PowerShell parses: $Path"
    return $ast
}
function Assert-Checksums {
    param([string]$Directory, [string[]]$ExpectedNames)
    $lines = [IO.File]::ReadAllLines((Join-Path $Directory 'SHA256SUMS'))
    Assert-Equal $ExpectedNames.Count $lines.Count 'Checksum file contains exactly the generated upload assets'
    $names = foreach ($line in $lines) {
        Assert-True ($line -cmatch '\A([a-f0-9]{64})  ([A-Za-z0-9._-]+)\z') 'Checksum record is safe and valid'
        $hash = $Matches[1]
        $name = $Matches[2]
        Assert-Equal (Get-FileHash -LiteralPath (Join-Path $Directory $name) -Algorithm SHA256).Hash.ToLowerInvariant() $hash "Checksum matches $name"
        $name
    }
    Assert-Equal (($ExpectedNames | Sort-Object) -join '|') (($names | Sort-Object) -join '|') 'Checksums name the intended assets'
}

function Invoke-TestGit {
    param([string[]]$Arguments)
    $output = @(& git @Arguments)
    if ($LASTEXITCODE -ne 0) { throw "Fixture git command failed: $($Arguments -join ' ')" }
    return $output
}
function Invoke-TestScoopUpdate {
    param([string]$ScriptPath, [int]$ExpectedExitCode = 0)
    $ErrorActionPreference = 'Continue'
    $output = @(& (Get-Process -Id $PID).Path -NoLogo -NoProfile -File $ScriptPath 2>&1)
    $exitCode = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    Assert-Equal $ExpectedExitCode $exitCode ("Scoop update exit code: " + ($output -join "`n"))
    return $output
}

function Get-ChocolateyWebFile {
    [CmdletBinding()]
    param(
        [string]$PackageName, [string]$FileFullPath, [string]$Url, [string]$Url64bit,
        [string]$Checksum, [string]$ChecksumType, [string]$Checksum64, [string]$ChecksumType64
    )
    $mockState.DownloadCalls++
    $mockState.DownloadArguments = @{} + $PSBoundParameters
    $mockState.Events.Add('download-and-verify')
    if ($mockState.FailDownload) { throw 'mock checksum mismatch' }
    $FileFullPath
}
function Get-ChocolateyUnzip {
    [CmdletBinding()]
    param([string]$FileFullPath, [string]$Destination, [string]$PackageName)
    $mockState.Calls++
    $mockState.Arguments = @{} + $PSBoundParameters
    $mockState.Events.Add('unzip')
}

function Install-ChocolateyPath {
    param([string]$PathToInstall, [string]$PathType)
    $mockState.InstallPathArguments = @{} + $PSBoundParameters
    $mockState.Events.Add('install-path')
}
function Uninstall-ChocolateyPath {
    param([string]$PathToUninstall, [string]$PathType)
    $mockState.UninstallPathArguments = @{} + $PSBoundParameters
    $mockState.Events.Add('uninstall-path')
}

try {
    [void][IO.Directory]::CreateDirectory($tempRoot)
    $scripts = Join-Path $tempRoot 'scripts'
    $fixtureInputs = Join-Path $tempRoot 'fixture-input'
    [void][IO.Directory]::CreateDirectory($scripts)
    [void][IO.Directory]::CreateDirectory($fixtureInputs)
    $packageScript = Join-Path $scripts 'package.ps1'
    [IO.File]::Copy((Join-Path $root 'scripts/package.ps1'), $packageScript)
    $versionLine = [regex]::Match([IO.File]::ReadAllText((Join-Path $root 'Cargo.toml')), '(?m)^version\s*=\s*"(?<version>[^"\r\n]+)"')
    $version = $versionLine.Groups['version'].Value
    $cargoText = "[package]`nname = `"autojump-windows`"`nversion = `"$version`"`n`n[dependencies.example]`nversion = `"9.9.9`"`n"
    $cargoPath = Join-Path $tempRoot 'Cargo.toml'
    Write-TestFile $cargoPath $cargoText
    foreach ($name in @('README.md', 'README.zh-CN.md')) { Write-TestFile (Join-Path $tempRoot $name) "Fixture release documentation: $name`n" }
    [IO.File]::Copy($ExecutablePath, (Join-Path $fixtureInputs 'autojump-windows.exe'))
    foreach ($item in @(
        @{ Source = 'powershell/autojump-windows-init.ps1'; Name = 'autojump-windows-init.ps1' },
        @{ Source = 'scripts/install.ps1'; Name = 'install.ps1' },
        @{ Source = 'LICENSE'; Name = 'LICENSE' }, @{ Source = 'NOTICE'; Name = 'NOTICE' }
    )) { [IO.File]::Copy((Join-Path $root $item.Source), (Join-Path $fixtureInputs $item.Name)) }
    Write-TestFile (Join-Path $scripts 'build.ps1') @'
param([string]$Destination)
$ErrorActionPreference = 'Stop'
[void][IO.Directory]::CreateDirectory($Destination)
foreach ($file in [IO.Directory]::GetFiles((Join-Path $PSScriptRoot '../fixture-input'))) {
    [IO.File]::Copy($file, (Join-Path $Destination ([IO.Path]::GetFileName($file))), $true)
}
[IO.File]::WriteAllText((Join-Path $PSScriptRoot '../build-called'), 'yes')
'@
    [void](Assert-Syntax $packageScript)
    [void](Assert-Syntax (Join-Path $root 'tests/packaging.tests.ps1'))
    $workflow = [IO.File]::ReadAllText((Join-Path $root '.github/workflows/release.yml'))
    $trigger = [regex]::Match($workflow, '(?ms)^on:\r?\n(?<body>.*?)(?=^[^\s])')
    Assert-Equal "  release:`n    types: [published]" $trigger.Groups['body'].Value.Replace("`r`n", "`n").TrimEnd() 'Release workflow has only the published-release trigger'
    Assert-True ($workflow -match '(?m)^  contents: write\s*$') 'Release workflow requests contents write for attaching assets'
    Assert-True ($workflow.Contains('REPOSITORY_URL: ${{ github.server_url }}/${{ github.repository }}')) 'Workflow derives the actual repository URL from GitHub context'
    Assert-True ($workflow.Contains('GH_TOKEN: ${{ secrets.GITHUB_TOKEN }}')) 'Upload uses only the built-in GitHub token'
    Assert-True ($workflow.Contains('gh release upload $env:RELEASE_TAG @assets --clobber --repo $env:GH_REPO')) 'Workflow uploads an explicit asset list without creating a release'
    Assert-True (-not $workflow.Contains('gh release create') -and -not $workflow.Contains('choco push')) 'Workflow does not create releases or publish to package registries'
    $runBlocks = [regex]::Matches($workflow, '(?ms)^        run: \|\r?\n(?<body>(?:(?:          [^\r\n]*|)\r?\n)+)')
    Assert-Equal 4 $runBlocks.Count 'All multiline workflow PowerShell blocks are discovered'
    $scoopStep = [regex]::Match($workflow, '(?ms)^      - name: Update Scoop bucket\r?\n        run: \|\r?\n(?<body>.*)\z')
    Assert-True $scoopStep.Success 'Release workflow includes the Scoop update step'
    Assert-True ($workflow.IndexOf('gh release upload') -lt $workflow.IndexOf('- name: Check out main for Scoop')) 'Main is checked out only after uploading release assets'
    Assert-True ($workflow.Replace("`r`n", "`n").Contains("          ref: main`n          path: scoop-main`n          sparse-checkout: bucket")) 'Scoop update uses a separate main checkout restricted to the bucket'
    Assert-True ($workflow.Contains('git push origin HEAD:refs/heads/main')) 'Scoop update pushes explicitly to main'
    Assert-True (-not $workflow.Contains('--force') -and -not $workflow.Contains('--no-verify')) 'Scoop update does not force push or bypass hooks'
    $bucket = [IO.File]::ReadAllText((Join-Path $root 'bucket/autojump-windows.json')) | ConvertFrom-Json
    Assert-True ($bucket.version -cmatch '\A(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\z') 'Bucket contains a stable published version'
    Assert-Equal "https://github.com/ZoeyWoohoo/autojump-windows/releases/download/v$($bucket.version)/autojump-windows-$($bucket.version)-windows-x64.zip" $bucket.architecture.'64bit'.url 'Bucket downloads a versioned release ZIP'
    Assert-True ($bucket.architecture.'64bit'.hash -cmatch '\A[a-f0-9]{64}\z') 'Bucket contains a SHA256 checksum'
    Assert-Equal 'autojump-windows.exe' $bucket.bin 'Bucket exposes the backend'
    Assert-Equal '.' $bucket.env_add_path 'Bucket exposes the integration script directory'
    foreach ($name in @('README.md', 'README.zh-CN.md')) {
        $documentation = [IO.File]::ReadAllText((Join-Path $root $name))
        Assert-True ($documentation.Contains('scoop bucket add autojump-windows https://github.com/ZoeyWoohoo/autojump-windows')) "$name adds the project bucket"
        Assert-True ($documentation.Contains('scoop install autojump-windows/autojump-windows')) "$name installs from the project bucket"
    }
    foreach ($block in $runBlocks) {
        $tokens = $null
        $errors = $null
        $code = [regex]::Replace($block.Groups['body'].Value, '(?m)^          ', '')
        [void][Management.Automation.Language.Parser]::ParseInput($code, [ref]$tokens, [ref]$errors)
        Assert-Equal 0 $errors.Count 'Workflow PowerShell block has valid syntax'
    }
    $localOutput = @(& $packageScript)
    Assert-True ([IO.File]::Exists((Join-Path $tempRoot 'build-called'))) 'Default packaging invokes build.ps1'
    Assert-True (($localOutput -join "`n").Contains('local packages only')) 'Missing repository is explicitly reported as local-only'
    $release = Join-Path $tempRoot 'dist/release'
    $exeName = "autojump-windows-$version-windows-x64.exe"
    $zipName = "autojump-windows-$version-windows-x64.zip"
    $manifestZipName = "autojump-windows-$version-manifests.zip"
    $scoopName = 'autojump-windows.json'
    Assert-Checksums $release @($exeName, $zipName)
    Assert-Equal 0 @([IO.Directory]::GetFiles($release, '*.json')).Count 'No online Scoop manifest without a URL'
    Assert-True (-not [IO.Directory]::Exists((Join-Path $release "packaging-$version"))) 'No online manifests without a URL'
    Assert-Equal (Get-FileHash -LiteralPath $ExecutablePath).Hash (Get-FileHash -LiteralPath (Join-Path $release $exeName)).Hash 'Versioned executable is the original standalone executable'

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::OpenRead((Join-Path $release $zipName))
    $expectedBundle = @('autojump-windows.exe', 'autojump-windows-init.ps1', 'install.ps1', 'LICENSE', 'NOTICE', 'README.md', 'README.zh-CN.md')
    try {
        Assert-Equal (($expectedBundle | Sort-Object) -join '|') (($zip.Entries.FullName | Sort-Object) -join '|') 'Zip contains exactly seven root-level release files'
    } finally { $zip.Dispose() }
    $extracted = Join-Path $tempRoot 'extracted'
    [IO.Compression.ZipFile]::ExtractToDirectory((Join-Path $release $zipName), $extracted)
    foreach ($name in $expectedBundle) {
        $source = if ($name.StartsWith('README.')) { Join-Path $tempRoot $name } else { Join-Path $fixtureInputs $name }
        Assert-Equal (Get-FileHash -LiteralPath $source).Hash (Get-FileHash -LiteralPath (Join-Path $extracted $name)).Hash "Zip preserves $name"
    }
    [IO.File]::Delete((Join-Path $tempRoot 'build-called'))
    $onlineOutput = @(& $packageScript -UseExistingDist -RepositoryUrl 'https://github.com/test-owner/test-repository.git/')
    Assert-True (-not [IO.File]::Exists((Join-Path $tempRoot 'build-called'))) 'UseExistingDist avoids building but validates the inputs'
    Assert-True (($onlineOutput -join "`n").Contains('no remote publication')) 'Manifest generation is not presented as publication'
    Assert-Checksums $release @($exeName, $zipName, $manifestZipName, $scoopName)
    $manifestRoot = Join-Path $release "packaging-$version"
    $winget = Join-Path $manifestRoot "winget/test-owner.autojump-windows/$version"
    $zipUrl = "https://github.com/test-owner/test-repository/releases/download/v$version/$zipName"
    $zipHash = (Get-FileHash -LiteralPath (Join-Path $release $zipName)).Hash.ToLowerInvariant()
    $yamlFiles = [IO.Directory]::GetFiles($winget, '*.yaml')
    Assert-Equal 3 $yamlFiles.Count 'WinGet uses a three-file manifest'
    foreach ($yaml in $yamlFiles) {
        $text = [IO.File]::ReadAllText($yaml)
        Assert-True ($text.Contains("PackageIdentifier: 'test-owner.autojump-windows'")) 'WinGet identifier derives from the owner'
        Assert-True ($text.Contains("PackageVersion: '$version'")) 'WinGet version derives from the package table, not dependencies'
        Assert-True ($text.Contains('ManifestVersion: 1.9.0')) 'WinGet uses requested schema version'
    }
    $installer = [IO.File]::ReadAllText((Join-Path $winget 'test-owner.autojump-windows.installer.yaml'))
    foreach ($field in @('InstallerType: zip', 'NestedInstallerType: portable', 'ArchiveBinariesDependOnPath: true', '- RelativeFilePath: autojump-windows.exe', '- Architecture: x64', '- autojump-windows', "InstallerUrl: '$zipUrl'", "InstallerSha256: $zipHash")) {
        Assert-True ($installer.Contains($field)) "WinGet installer includes $field"
    }
    Assert-True ($installer -notmatch '(?m)^Scope:') 'Portable installer does not declare an unsupported scope'
    $locale = [IO.File]::ReadAllText((Join-Path $winget 'test-owner.autojump-windows.locale.en-US.yaml'))
    Assert-True ($locale.Contains("Publisher: 'test-owner'")) 'Publisher is the provided owner'
    Assert-True ($locale.Contains("PackageUrl: 'https://github.com/test-owner/test-repository'")) 'Repository URL is normalized'
    if ($ValidateWinGet) {
        $wingetCommand = Get-Command winget -CommandType Application -ErrorAction Stop
        $validation = @(& $wingetCommand.Source validate --manifest $winget --disable-interactivity)
        Assert-True ($LASTEXITCODE -eq 0) ("WinGet validation: " + ($validation -join "`n"))
        $validation | Out-Host
    }
    $scoop = [IO.File]::ReadAllText((Join-Path $release $scoopName)) | ConvertFrom-Json
    Assert-Equal $version $scoop.version 'Scoop version matches Cargo'
    Assert-Equal $zipUrl $scoop.architecture.'64bit'.url 'Scoop uses versioned zip URL'
    Assert-Equal $zipHash $scoop.architecture.'64bit'.hash 'Scoop checksum matches zip'
    Assert-Equal 'autojump-windows.exe' $scoop.bin 'Scoop exposes the backend'
    Assert-Equal 'GPL-3.0-or-later' $scoop.license 'Scoop has the project license'
    Assert-Equal '.' $scoop.env_add_path 'Scoop exposes the current installation directory for static script loading'
    Assert-Equal 0 @($scoop.PSObject.Properties.Name | Where-Object { $_ -in @('pre_install', 'post_install', 'persist', 'env_set') }).Count 'Scoop has no profile or history mutations'
    $origin = Join-Path $tempRoot 'bucket-origin.git'
    $seed = Join-Path $tempRoot 'bucket-seed'
    $workspace = Join-Path $tempRoot 'workflow-run'
    $checkout = Join-Path $workspace 'scoop-main'
    $generatedDirectory = Join-Path $workspace 'dist/release'
    $updateScript = Join-Path $tempRoot 'update-scoop.ps1'
    $scoopCode = [regex]::Replace($scoopStep.Groups['body'].Value, '(?m)^          ', '')
    Write-TestFile $updateScript $scoopCode
    [void][IO.Directory]::CreateDirectory((Join-Path $seed 'bucket'))
    [void][IO.Directory]::CreateDirectory($generatedDirectory)
    Invoke-TestGit -Arguments @('init', '--quiet', '--bare', '--initial-branch=main', $origin) | Out-Null
    Invoke-TestGit -Arguments @('init', '--quiet', '--initial-branch=main', $seed) | Out-Null
    $initialManifest = [IO.File]::ReadAllText((Join-Path $release $scoopName)) | ConvertFrom-Json
    $initialManifest.version = '0.0.0'
    Write-TestFile (Join-Path $seed 'bucket/autojump-windows.json') ($initialManifest | ConvertTo-Json -Depth 6)
    Write-TestFile (Join-Path $seed 'unrelated.txt') 'original'
    Invoke-TestGit -Arguments @('-C', $seed, 'add', '--', 'bucket/autojump-windows.json', 'unrelated.txt') | Out-Null
    Invoke-TestGit -Arguments @('-C', $seed, '-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid', 'commit', '--quiet', '-m', 'Initial fixture') | Out-Null
    Invoke-TestGit -Arguments @('-C', $seed, 'remote', 'add', 'origin', $origin) | Out-Null
    Invoke-TestGit -Arguments @('-C', $seed, 'push', '--quiet', 'origin', 'HEAD:refs/heads/main') | Out-Null
    Invoke-TestGit -Arguments @('clone', '--quiet', '--branch', 'main', $origin, $checkout) | Out-Null
    $generatedManifest = Join-Path $generatedDirectory $scoopName
    $committedManifest = Join-Path $checkout 'bucket/autojump-windows.json'
    [IO.File]::Copy((Join-Path $release $scoopName), $generatedManifest)
    Write-TestFile (Join-Path $checkout 'unrelated.txt') 'unrelated local change'
    Invoke-TestGit -Arguments @('-C', $checkout, 'add', '--', 'unrelated.txt') | Out-Null
    $savedEnvironment = @{}
    foreach ($name in @('GITHUB_WORKSPACE', 'PACKAGE_VERSION', 'RELEASE_TAG')) { $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process') }
    try {
        $env:GITHUB_WORKSPACE = $workspace
        $env:PACKAGE_VERSION = $version
        $env:RELEASE_TAG = "v$version"
        Invoke-TestScoopUpdate $updateScript | Out-Null
        Assert-Equal (Get-FileHash -LiteralPath $generatedManifest).Hash (Get-FileHash -LiteralPath $committedManifest).Hash 'Scoop update preserves the uploaded manifest exactly'
        $commit = (Invoke-TestGit -Arguments @('-C', $checkout, 'rev-parse', 'HEAD')) -join ''
        Assert-Equal $commit ((Invoke-TestGit -Arguments @('--git-dir', $origin, 'rev-parse', 'refs/heads/main')) -join '') 'Scoop commit reaches main in the isolated local remote'
        Assert-Equal "chore(scoop): update release v$version" ((Invoke-TestGit -Arguments @('-C', $checkout, 'log', '-1', '--format=%s')) -join '') 'Scoop commit names the released tag'
        Assert-Equal 'github-actions[bot]' ((Invoke-TestGit -Arguments @('-C', $checkout, 'log', '-1', '--format=%an')) -join '') 'Scoop commit uses the Actions bot identity'
        Assert-Equal 'bucket/autojump-windows.json' ((Invoke-TestGit -Arguments @('-C', $checkout, 'diff-tree', '--no-commit-id', '--name-only', '-r', 'HEAD')) -join '') 'Scoop commit excludes unrelated staged changes'
        Assert-Equal 'unrelated local change' ([IO.File]::ReadAllText((Join-Path $checkout 'unrelated.txt'))) 'Scoop update preserves unrelated working files'
        $unchangedOutput = @(Invoke-TestScoopUpdate $updateScript)
        Assert-True (($unchangedOutput -join "`n").Contains('Scoop manifest is unchanged.')) 'An unchanged manifest is reported'
        Assert-Equal $commit ((Invoke-TestGit -Arguments @('-C', $checkout, 'rev-parse', 'HEAD')) -join '') 'An unchanged manifest creates no empty commit'
        $env:PACKAGE_VERSION = '0.0.0'
        $env:RELEASE_TAG = 'v0.0.0'
        Write-TestFile $generatedManifest ($initialManifest | ConvertTo-Json -Depth 6)
        $olderOutput = @(Invoke-TestScoopUpdate $updateScript)
        Assert-True (($olderOutput -join "`n").Contains('Scoop bucket already has a newer version.')) 'An older release is skipped'
        Assert-Equal $version (([IO.File]::ReadAllText($committedManifest) | ConvertFrom-Json).version) 'An older release cannot downgrade the bucket'
        Assert-Equal $commit ((Invoke-TestGit -Arguments @('-C', $checkout, 'rev-parse', 'HEAD')) -join '') 'An older release creates no commit'
        Invoke-TestGit -Arguments @('-C', $seed, 'fetch', '--quiet', 'origin', 'main') | Out-Null
        Invoke-TestGit -Arguments @('-C', $seed, 'merge', '--quiet', '--ff-only', 'origin/main') | Out-Null
        Write-TestFile (Join-Path $seed 'unrelated.txt') 'concurrent remote change'
        Invoke-TestGit -Arguments @('-C', $seed, 'add', '--', 'unrelated.txt') | Out-Null
        Invoke-TestGit -Arguments @('-C', $seed, '-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid', 'commit', '--quiet', '-m', 'Concurrent fixture change') | Out-Null
        Invoke-TestGit -Arguments @('-C', $seed, 'push', '--quiet', 'origin', 'HEAD:refs/heads/main') | Out-Null
        $remoteCommit = (Invoke-TestGit -Arguments @('--git-dir', $origin, 'rev-parse', 'refs/heads/main')) -join ''
        $nextManifest = [IO.File]::ReadAllText((Join-Path $release $scoopName)) | ConvertFrom-Json
        $releaseVersion = [version]$version
        $nextManifest.version = "$($releaseVersion.Major).$($releaseVersion.Minor).$($releaseVersion.Build + 1)"
        Write-TestFile $generatedManifest ($nextManifest | ConvertTo-Json -Depth 6)
        $env:PACKAGE_VERSION = $nextManifest.version
        $env:RELEASE_TAG = "v$($nextManifest.version)"
        $rejectedOutput = @(Invoke-TestScoopUpdate $updateScript -ExpectedExitCode 1)
        Assert-True (($rejectedOutput -join "`n").Contains('Could not push the Scoop manifest to main.')) 'A rejected push is reported as a failure'
        Assert-Equal $remoteCommit ((Invoke-TestGit -Arguments @('--git-dir', $origin, 'rev-parse', 'refs/heads/main')) -join '') 'A rejected push cannot overwrite concurrent main changes'
    } finally {
        foreach ($name in $savedEnvironment.Keys) { [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name], 'Process') }
    }
    [xml]$nuspec = [IO.File]::ReadAllText((Join-Path $manifestRoot 'chocolatey/autojump-windows.nuspec'))
    Assert-Equal 'autojump-windows' $nuspec.package.metadata.id 'Chocolatey package id'
    Assert-Equal $version $nuspec.package.metadata.version 'Chocolatey version matches Cargo'
    Assert-Equal 'test-owner' $nuspec.package.metadata.authors 'Chocolatey authors derive from owner'
    Assert-Equal 'https://github.com/test-owner/test-repository' $nuspec.package.metadata.projectUrl 'Chocolatey project URL'
    Assert-Equal 'chocolatey' $nuspec.package.metadata.dependencies.dependency.id 'Chocolatey declares the helper runtime dependency'
    Assert-Equal '[2.3.0,)' $nuspec.package.metadata.dependencies.dependency.version 'Chocolatey requires the version that provides PATH uninstall'
    $installScript = Join-Path $manifestRoot 'chocolatey/tools/chocolateyinstall.ps1'
    $installAst = Assert-Syntax $installScript
    $commands = @($installAst.FindAll({ param($node) $node -is [Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() })
    Assert-Equal 'Get-ChocolateyWebFile|Get-ChocolateyUnzip|Install-ChocolateyPath' ($commands -join '|') 'Chocolatey calls only official download, unzip and PATH helpers'
    $toolsPath = Split-Path -Parent $installScript
    $archivePath = Join-Path $toolsPath $zipName
    $beforeTools = [IO.Directory]::GetFiles($toolsPath) -join '|'
    $installOutput = @(& $installScript)
    Assert-Equal 0 $installOutput.Count 'Mock installation is silent'
    Assert-Equal 1 $mockState.DownloadCalls 'Chocolatey calls the mocked download helper once'
    Assert-Equal 1 $mockState.Calls 'Chocolatey calls the mocked unzip helper once'
    Assert-Equal 'download-and-verify|unzip|install-path' ($mockState.Events -join '|') 'Checksum verification precedes extraction and PATH registration'
    Assert-Equal $toolsPath $mockState.InstallPathArguments.PathToInstall 'Chocolatey exposes the static script directory'
    Assert-Equal 'User' $mockState.InstallPathArguments.PathType 'Chocolatey registers only user PATH'
    Assert-Equal 8 $mockState.DownloadArguments.Count 'All expected download helper arguments are supplied'
    Assert-Equal 'autojump-windows' $mockState.DownloadArguments.PackageName 'Download helper package name'
    Assert-Equal $archivePath $mockState.DownloadArguments.FileFullPath 'Download helper writes the versioned archive into tools'
    foreach ($key in @('Url', 'Url64bit')) { Assert-Equal $zipUrl $mockState.DownloadArguments[$key] "Helper $key uses the same zip" }
    foreach ($key in @('Checksum', 'Checksum64')) { Assert-Equal $zipHash $mockState.DownloadArguments[$key] "Helper $key verifies the same hash" }
    foreach ($key in @('ChecksumType', 'ChecksumType64')) { Assert-Equal 'sha256' $mockState.DownloadArguments[$key] "Helper $key requires SHA256" }
    Assert-Equal 3 $mockState.Arguments.Count 'Unzip uses the official three-argument interface'
    Assert-Equal 'autojump-windows' $mockState.Arguments.PackageName 'Unzip helper package name'
    Assert-Equal $archivePath $mockState.Arguments.FileFullPath 'Unzip helper extracts the verified archive'
    Assert-Equal $toolsPath $mockState.Arguments.Destination 'Unzip helper extracts into tools for automatic exe shim'
    $mockState.FailDownload = $true
    Assert-Throws { & $installScript } 'mock checksum mismatch'
    Assert-Equal 1 $mockState.Calls 'Failed checksum does not extract an archive'
    $mockState.FailDownload = $false
    Assert-Equal $beforeTools ([IO.Directory]::GetFiles($toolsPath) -join '|') 'Mock installation does not mutate files'
    $uninstallScript = Join-Path $toolsPath 'chocolateyuninstall.ps1'
    $uninstallAst = Assert-Syntax $uninstallScript
    $uninstallCommands = @($uninstallAst.FindAll({ param($node) $node -is [Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() })
    Assert-Equal 'Uninstall-ChocolateyPath' ($uninstallCommands -join '|') 'Chocolatey uninstall only unregisters its PATH entry'
    & $uninstallScript
    Assert-Equal $toolsPath $mockState.UninstallPathArguments.PathToUninstall 'Chocolatey removes only its tools directory from PATH'
    Assert-Equal 'User' $mockState.UninstallPathArguments.PathType 'Chocolatey uninstall uses the same PATH scope'
    Assert-Equal 0 @([IO.Directory]::GetFiles($release, '*.nupkg')).Count 'Packaging never fabricates a NuGet zip'
    $manifestZip = [IO.Compression.ZipFile]::OpenRead((Join-Path $release $manifestZipName))
    try { Assert-Equal 9 $manifestZip.Entries.Count 'Manifest archive contains three YAML files, Scoop, nuspec, install/uninstall scripts, LICENSE and NOTICE' } finally { $manifestZip.Dispose() }

    foreach ($bad in @(
        '', 'http://github.com/test-owner/test-repository', 'https://example.com/test-owner/test-repository',
        'https://github.com/user:password@test-owner/autojump', 'https://github.com/-owner/repo',
        'https://github.com/owner-/repo', 'https://github.com/ow--ner/repo',
        'https://github.com/test-owner/..', 'https://github.com/test-owner/.git',
        'https://github.com/test-owner/test-repository?x=1', 'https://github.com/test-owner/test-repository#fragment',
        'https://github.com/test-owner/auto%27jump', "https://github.com/test-owner/auto'jump",
        "https://github.com/test-owner/test-repository`n", "https://github.com/test-owner/test-repository`0", ' https://github.com/test-owner/test-repository'
    )) { Assert-Throws { & $packageScript -UseExistingDist -RepositoryUrl $bad } 'RepositoryUrl' }
    Assert-Throws { & $packageScript -UseExistingDist -ReleaseTag 'v9.9.9' } 'Release tag must be'
    Assert-Throws { & $packageScript -UseExistingDist -ReleaseTag "v$version`n" } 'Release tag must be'
    Write-TestFile $cargoPath ($cargoText.Replace("version = `"$version`"", 'version = "9.9.8"'))
    Assert-Throws { & $packageScript -UseExistingDist } 'Executable version does not match'
    Write-TestFile $cargoPath ($cargoText.Replace("version = `"$version`"", 'version = "0.1.0-preview.1"'))
    Assert-Throws { & $packageScript -UseExistingDist } 'stable package version'
    Write-TestFile $cargoPath $cargoText
    $distExe = Join-Path $tempRoot 'dist/autojump-windows.exe'
    [IO.File]::WriteAllBytes($distExe, [byte[]]@(1, 2, 3))
    Assert-Throws { & $packageScript -UseExistingDist } 'Windows PE image'
    [IO.File]::Copy($ExecutablePath, $distExe, $true)
    $readme = Join-Path $tempRoot 'README.zh-CN.md'
    [IO.File]::Delete($readme)
    Assert-Throws { & $packageScript -UseExistingDist } 'Required release document is missing'
    Write-TestFile $readme 'Restored fixture documentation'
    & $packageScript -UseExistingDist -RepositoryUrl 'https://github.com/test-owner/test-repository' -ReleaseTag $version | Out-Null
    $scoopNoV = [IO.File]::ReadAllText((Join-Path $release $scoopName)) | ConvertFrom-Json
    Assert-Equal "https://github.com/test-owner/test-repository/releases/download/$version/$zipName" $scoopNoV.architecture.'64bit'.url 'Unprefixed release tags are preserved in download URLs'
    & $packageScript -UseExistingDist | Out-Null
    Assert-True (-not [IO.File]::Exists((Join-Path $release $manifestZipName))) 'Local-only rebuild removes stale manifest archive'
    Assert-True (-not [IO.File]::Exists((Join-Path $release $scoopName))) 'Local-only rebuild removes stale Scoop manifest'
    Assert-True (-not [IO.Directory]::Exists($manifestRoot)) 'Local-only rebuild removes stale manifest directory'
    Assert-Checksums $release @($exeName, $zipName)
    Assert-Equal 0 @([IO.Directory]::GetDirectories($release, '.autojump-package-*')).Count 'Package staging directories are cleaned'
    "PASS: $script:assertions packaging assertions (offline fixture; no publication)"
} finally {
    if ([IO.Directory]::Exists($tempRoot)) {
        foreach ($file in [IO.Directory]::EnumerateFiles($tempRoot, '*', [IO.SearchOption]::AllDirectories)) {
            [IO.File]::SetAttributes($file, [IO.FileAttributes]::Normal)
        }
        [IO.Directory]::Delete($tempRoot, $true)
    }
}
