param([string]$ExecutablePath = "$PSScriptRoot\..\target\release\autojump-windows.exe")

$ExecutablePath = [System.IO.Path]::GetFullPath($ExecutablePath)
if (-not [System.IO.File]::Exists($ExecutablePath)) {
    throw "Rust CLI not found: $ExecutablePath. Build target/release/autojump-windows.exe before running these tests."
}
$integrationPath = [System.IO.Path]::GetFullPath("$PSScriptRoot\..\powershell\autojump-windows-init.ps1")
$originalLocation = $ExecutionContext.SessionState.Path.CurrentLocation.Path
$originalDataDirectory = $env:AUTOJUMP_WINDOWS_DATA_DIR
$originalExecutable = $env:AUTOJUMP_WINDOWS_EXE
$originalPath = $env:PATH
$originalErrorActionPreference = $ErrorActionPreference
$originalNativeErrorPreference = $PSNativeCommandUseErrorActionPreference
$originalEncoding = [Console]::OutputEncoding
$functionNames = @('prompt', 'j', 'jc', 'jo', 'jco', 'autojump-windows', 'Invoke-AutojumpWindows', 'Invoke-AutojumpWindowsBackend',
    'Get-AutojumpWindowsConstantArgument', 'Update-AutojumpWindowsLocation', 'Invoke-AutojumpWindowsTestCli', 'Invoke-AutojumpWindowsTestFailure')
$savedFunctions = @{}
foreach ($name in $functionNames) {
    $item = Get-Item -LiteralPath "Function:$name" -ErrorAction SilentlyContinue
    $savedFunctions[$name] = if ($null -ne $item) { $item.ScriptBlock } else { $null }
}
$variableNames = @('AutojumpWindowsExecutablePath', 'AutojumpWindowsOriginalPrompt', 'AutojumpWindowsPromptWrapper',
    'AutojumpWindowsTestPromptCalls', 'AutojumpWindowsTestObservedExitCode', 'AutojumpWindowsTestCalls',
    'AutojumpWindowsTestEvents', 'AutojumpWindowsTestOutputPath', 'AutojumpWindowsTestAstExecuted',
    'AutojumpWindowsTestFailures', 'LASTEXITCODE')
$savedVariables = @{}
foreach ($name in $variableNames) {
    $variable = $ExecutionContext.SessionState.PSVariable.Get($name)
    $savedVariables[$name] = if ($null -ne $variable) { @{ Value = $variable.Value } } else { $null }
}
$tempRoot = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), 'autojump-windows-tests-' + [guid]::NewGuid().ToString('N'))
$assertions = 0
$openedPaths = [System.Collections.Generic.List[string]]::new()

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

function Assert-Location {
    param([string]$Expected, [string]$Message)
    Assert-Equal $Expected $ExecutionContext.SessionState.Path.CurrentLocation.ProviderPath $Message
}

function Invoke-TestCli {
    param([string[]]$Arguments)
    $lines = @(& $ExecutablePath @Arguments 2>&1)
    if ($LASTEXITCODE -ne 0) { throw "CLI failed ($LASTEXITCODE): $($Arguments -join ' '): $($lines -join [Environment]::NewLine)" }
    return $lines
}

function Get-DirectoryWeight {
    param([string]$Path)
    $pattern = '^\s*(?<weight>\d+(?:\.\d+)?)\s*:?\s+' + [regex]::Escape($Path) + '\s*$'
    foreach ($line in @(Invoke-TestCli -Arguments @('--stat'))) {
        if ([string]$line -match $pattern) {
            return [double]::Parse($Matches['weight'], [System.Globalization.CultureInfo]::InvariantCulture)
        }
    }
    throw "Directory missing from --stat: $Path"
}

function Get-TestCompletions {
    param([string]$Line)
    return (TabExpansion2 -inputScript $Line -cursorColumn $Line.Length).CompletionMatches
}

function Assert-Completion {
    param([object[]]$Matches, [string]$Path, [string]$Message)
    $quoted = "'" + $Path.Replace("'", "''") + "'"
    $found = @($Matches | Where-Object { $_.CompletionText -ceq $quoted })
    Assert-Equal 1 $found.Count $Message
    $tokens = $null
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput('j ' + $found[0].CompletionText, [ref]$tokens, [ref]$errors)
    Assert-Equal 0 $errors.Count "$Message parses safely"
    $command = $ast.EndBlock.Statements[0].PipelineElements[0]
    Assert-True ($command.CommandElements[1] -is [System.Management.Automation.Language.StringConstantExpressionAst]) "$Message is a literal"
    Assert-Equal $Path $command.CommandElements[1].Value "$Message preserves the exact path"
}

function Assert-NoCompletion {
    param([object[]]$Matches, [string]$Path, [string]$Message)
    $quoted = "'" + $Path.Replace("'", "''") + "'"
    Assert-Equal 0 @($Matches | Where-Object { $_.CompletionText -ceq $quoted }).Count $Message
}

try {
    $ErrorActionPreference = 'Stop'
    $PSNativeCommandUseErrorActionPreference = $false
    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
    [void][System.IO.Directory]::CreateDirectory($tempRoot)
    $dataDirectory = [System.IO.Path]::Combine($tempRoot, 'data')
    $emptyDirectory = [System.IO.Path]::Combine($tempRoot, 'empty-data')
    $start = [System.IO.Path]::Combine($tempRoot, 'start 工作 [base]')
    $group = [System.IO.Path]::Combine($tempRoot, 'group 工作 [root]')
    $quoted = [System.IO.Path]::Combine($group, "alpha 空格 '单引号' [方括号] (测试)")
    $multi = [System.IO.Path]::Combine($group, 'alpha beta 中文 [第二个]')
    $other = [System.IO.Path]::Combine($group, 'gamma 中文 [其他]')
    $outside = [System.IO.Path]::Combine($tempRoot, 'outside 工作 [scope]', 'alpha beta 外部 [独立]')
    $dash = [System.IO.Path]::Combine($tempRoot, '-leading 中文 [路径]')
    foreach ($directory in @($dataDirectory, $emptyDirectory, $start, $group, $quoted, $multi, $other, $outside, $dash)) {
        [void][System.IO.Directory]::CreateDirectory($directory)
    }
    $env:AUTOJUMP_WINDOWS_DATA_DIR = $dataDirectory

    $startupCode = @'
$ErrorActionPreference = 'Stop'
$before = @(Get-Module)
$global:probeCalls = 0
function global:Invoke-AutojumpWindowsStartupProbe { $global:probeCalls++; throw 'CLI invoked during startup' }
function global:prompt { 'original > ' }
$original = $function:prompt
$global:LASTEXITCODE = 73
$watch = [System.Diagnostics.Stopwatch]::StartNew()
$output = @(. '__INTEGRATION__' -ExecutablePath Invoke-AutojumpWindowsStartupProbe)
$watch.Stop()
if ($output.Count -ne 0 -or $global:probeCalls -ne 0 -or $global:LASTEXITCODE -ne 73) { throw 'Startup has side effects' }
if ($global:AutojumpWindowsOriginalPrompt -ne $original) { throw 'Original prompt not captured' }
foreach ($module in @(Get-Module)) {
    if ($module.Name -in @('Microsoft.PowerShell.Management', 'Microsoft.PowerShell.Utility') -and $module.Name -notin $before.Name) {
        throw ('Startup imported ' + $module.Name)
    }
}
$wrapper = $function:prompt
$env:AUTOJUMP_WINDOWS_EXE = 'Invoke-AutojumpWindowsStartupProbe'
. '__INTEGRATION__'
if ($global:AutojumpWindowsExecutablePath -ne $env:AUTOJUMP_WINDOWS_EXE) { throw 'Environment override ignored' }
$env:AUTOJUMP_WINDOWS_EXE = $null
. '__INTEGRATION__'
if ($global:AutojumpWindowsExecutablePath -ne '__DEFAULT_EXE__') { throw 'Default executable path incorrect' }
if ($function:prompt -ne $wrapper -or $global:AutojumpWindowsOriginalPrompt -ne $original -or $global:probeCalls -ne 0) { throw 'Reload is not idempotent' }
'OK ' + $watch.Elapsed.TotalMilliseconds.ToString([System.Globalization.CultureInfo]::InvariantCulture)
'@
    $defaultExecutable = [System.IO.Path]::Combine([System.IO.Path]::GetDirectoryName($integrationPath), 'autojump-windows.exe')
    $startupCode = $startupCode.Replace('__INTEGRATION__', $integrationPath.Replace("'", "''")).Replace('__DEFAULT_EXE__', $defaultExecutable.Replace("'", "''"))
    foreach ($sample in 1..3) {
        $processInfo = [System.Diagnostics.ProcessStartInfo]::new()
        $processInfo.FileName = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
        $processInfo.UseShellExecute = $false
        $processInfo.RedirectStandardOutput = $true
        $processInfo.RedirectStandardError = $true
        $processInfo.Arguments = '-NoLogo -NoProfile -NonInteractive -EncodedCommand ' + [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($startupCode))
        $process = [System.Diagnostics.Process]::Start($processInfo)
        try {
            $stdoutTask = $process.StandardOutput.ReadToEndAsync()
            $stderrTask = $process.StandardError.ReadToEndAsync()
            $process.WaitForExit()
            $stdout = $stdoutTask.GetAwaiter().GetResult()
            $stderr = $stderrTask.GetAwaiter().GetResult()
            Assert-Equal 0 $process.ExitCode "Cold startup sample $sample : $stderr"
            Assert-True ($stdout.StartsWith('OK ')) "Cold startup sample $sample produces only its result"
        } finally {
            $process.Dispose()
        }
    }

    $installSource = [IO.Path]::Combine($tempRoot, 'install-source')
    $installDestination = [IO.Path]::Combine($tempRoot, "install 工作 'quoted' [path]")
    [void][IO.Directory]::CreateDirectory($installSource)
    [IO.File]::Copy($ExecutablePath, "$installSource\autojump-windows.exe")
    [IO.File]::Copy($integrationPath, "$installSource\autojump-windows-init.ps1")
    foreach ($name in @('LICENSE', 'NOTICE', 'README.md', 'README.zh-CN.md')) {
        [IO.File]::Copy([IO.Path]::GetFullPath("$PSScriptRoot\..\$name"), "$installSource\$name")
    }
    [IO.File]::Copy("$PSScriptRoot\..\scripts\install.ps1", "$installSource\install.ps1")
    $userPathBeforeInstall = [Environment]::GetEnvironmentVariable('Path', 'User')
    $machinePathBeforeInstall = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $profileExists = [IO.File]::Exists($PROFILE.CurrentUserCurrentHost)
    $profileBefore = if ($profileExists) { [IO.File]::ReadAllText($PROFILE.CurrentUserCurrentHost) } else { $null }
    $dataBeforeInstall = [IO.Directory]::Exists($dataDirectory)
    $historyBeforeInstall = [IO.File]::Exists("$dataDirectory\history.log")
    [void][IO.Directory]::CreateDirectory($installDestination)
    [IO.File]::WriteAllText("$installDestination\autojump-windows.ps1", "throw 'Obsolete integration script'")
    [IO.File]::WriteAllText("$installDestination\unrelated.ps1", "'unrelated script'")
    $installed = & "$PSScriptRoot\..\scripts\install.ps1" -Source $installSource -Destination $installDestination -PathScope Process
    Assert-True (-not [IO.File]::Exists("$installDestination\autojump-windows.ps1")) 'Installer removes the obsolete script that shadows the executable'
    Assert-Equal "'unrelated script'" ([IO.File]::ReadAllText("$installDestination\unrelated.ps1")) 'Installer preserves unrelated files'
    Assert-Equal (". '" + (Join-Path $installDestination 'autojump-windows-init.ps1').Replace("'", "''") + "'") $installed.PowerShellProfileLine 'Installer prints a directly loaded one-line profile entry'
    Assert-Equal $true $installed.PathChanged 'Installer appends its directory to PATH'
    Assert-True ($env:PATH.EndsWith(';' + $installDestination)) 'Installer preserves preceding PATH entries'
    $pathAfterInstall = $env:PATH
    [IO.File]::WriteAllText("$installDestination\autojump-windows.ps1", "throw 'Obsolete integration script'")
    $reinstalled = & "$installDestination\install.ps1" -Destination ($installDestination + '\') -PathScope Process
    Assert-True (-not [IO.File]::Exists("$installDestination\autojump-windows.ps1")) 'In-place reinstall removes the obsolete integration script'
    Assert-Equal $false $reinstalled.PathChanged 'In-place reinstall does not duplicate PATH entries'
    Assert-Equal $pathAfterInstall $env:PATH 'Repeated installs leave PATH unchanged'
    $env:PATH = $originalPath + ';' + $installDestination.ToUpperInvariant() + '\'
    $reinstalled = & "$installDestination\install.ps1" -Destination ($installDestination + '\') -PathScope Process
    Assert-Equal $false $reinstalled.PathChanged 'PATH comparison ignores case and trailing separators'
    Assert-Equal $userPathBeforeInstall ([Environment]::GetEnvironmentVariable('Path', 'User')) 'Process-only installation never changes persistent user PATH'
    Assert-Equal $machinePathBeforeInstall ([Environment]::GetEnvironmentVariable('Path', 'Machine')) 'Installation never changes machine PATH'
    $env:PATH = $pathAfterInstall
    Assert-Equal $installDestination $installed.InstalledDirectory 'Standard installer copies to the requested directory'
    Assert-Equal $false $installed.ProfileChanged 'Standard installer does not edit the profile'
    foreach ($name in @('autojump-windows.exe', 'autojump-windows-init.ps1', 'install.ps1', 'LICENSE', 'NOTICE', 'README.md', 'README.zh-CN.md')) {
        Assert-True ([IO.File]::Exists("$installDestination\$name")) "Standard installer includes $name"
    }
    Assert-Equal $profileExists ([IO.File]::Exists($PROFILE.CurrentUserCurrentHost)) 'Standard installer does not create a profile'
    if ($profileExists) { Assert-Equal $profileBefore ([IO.File]::ReadAllText($PROFILE.CurrentUserCurrentHost)) 'Standard installer leaves existing profile unchanged' }
    Assert-Equal $dataBeforeInstall ([IO.Directory]::Exists($dataDirectory)) 'Standard installer does not create a history directory'
    Assert-Equal $historyBeforeInstall ([IO.File]::Exists("$dataDirectory\history.log")) 'Standard installer does not create a history file'
    $installParameters = (Get-Command "$PSScriptRoot\..\scripts\install.ps1").Parameters
    Assert-Equal $false $installParameters.ContainsKey('ReplaceZLocation') 'Standard installer has no tool-specific replacement option'
    Assert-Equal $false $installParameters.ContainsKey('ProfilePath') 'Standard installer has no profile-editing parameter'

    $standaloneBin = $installDestination
    $initCode = @'
$ErrorActionPreference = 'Stop'
$env:AUTOJUMP_WINDOWS_EXE = $null
function global:prompt { 'original > ' }
$global:LASTEXITCODE = 73
$command = Get-Command autojump-windows
if ($command.CommandType -ne 'Application' -or $command.Source -cne '__BACKEND__') { throw 'Bare command does not resolve to the bundled executable before initialization' }
$version = @(autojump-windows --version)
if ($LASTEXITCODE -ne 0 -or ($version -join "`n") -cne ((& '__BACKEND__' --version) -join "`n")) { throw 'Bare command cannot report the bundled executable version' }
$help = @(autojump-windows --help)
if ($LASTEXITCODE -ne 0 -or -not ($help -match '^Usage: autojump-windows')) { throw 'Bare command cannot report help before initialization' }
$global:LASTEXITCODE = 73
$timer = [Diagnostics.Stopwatch]::StartNew()
__PROFILE_LINE__
$timer.Stop()
if ($global:AutojumpWindowsExecutablePath -cne '__BACKEND__') { throw 'Static integration does not use its bundled executable' }
if ([IO.Directory]::Exists($env:AUTOJUMP_WINDOWS_DATA_DIR)) { throw 'Initialization accessed the database' }
if ($global:LASTEXITCODE -ne 73) { throw 'Initialization changed LASTEXITCODE' }
Set-Location -LiteralPath '__TARGET__'
$null = prompt
if ($global:LASTEXITCODE -ne 73) { throw 'Static prompt changed LASTEXITCODE' }
$stat = @(autojump-windows --stat)
if (-not ($stat -match [regex]::Escape('__TARGET__'))) { throw 'Static prompt did not record' }
Set-Location -LiteralPath '__GROUP__'
j alpha beta
if ($PWD.ProviderPath -cne '__TARGET__') { throw 'Standalone j did not navigate' }
Set-Location -LiteralPath '__GROUP__'
jc alpha beta
if ($PWD.ProviderPath -cne '__TARGET__') { throw 'Standalone jc did not navigate' }
Set-Location -LiteralPath '__GROUP__'
$line = 'j alpha beta'
$result = TabExpansion2 $line $line.Length
if ($result.CompletionMatches.Count -lt 1) { throw 'Standalone completion did not work' }
'OK standalone initialization'
'@
    $initCode = $initCode.Replace('__PROFILE_LINE__', $installed.PowerShellProfileLine).Replace('__BACKEND__', (Join-Path $standaloneBin 'autojump-windows.exe').Replace("'", "''")).Replace('__TARGET__', $multi.Replace("'", "''")).Replace('__GROUP__', $group.Replace("'", "''"))
    $processInfo = [Diagnostics.ProcessStartInfo]::new()
    $processInfo.FileName = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    $processInfo.UseShellExecute = $false
    $processInfo.RedirectStandardOutput = $true
    $processInfo.RedirectStandardError = $true
    $processInfo.EnvironmentVariables['PATH'] = $standaloneBin + ';' + $env:PATH
    $processInfo.EnvironmentVariables['AUTOJUMP_WINDOWS_DATA_DIR'] = "$tempRoot\standalone-data"
    $processInfo.Arguments = '-NoLogo -NoProfile -NonInteractive -EncodedCommand ' + [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($initCode))
    $process = [Diagnostics.Process]::Start($processInfo)
    try {
        $stdoutTask = $process.StandardOutput.ReadToEndAsync()
        $stderrTask = $process.StandardError.ReadToEndAsync()
        $process.WaitForExit()
        Assert-Equal 0 $process.ExitCode ('Standalone initialization: ' + $stderrTask.GetAwaiter().GetResult())
        Assert-Equal 'OK standalone initialization' $stdoutTask.GetAwaiter().GetResult().Trim() 'Standalone executable supports initialization, prompt, jumping and Tab'
    } finally { $process.Dispose() }

    Remove-Variable -Name AutojumpWindowsPromptWrapper -Scope Global -ErrorAction SilentlyContinue
    $global:AutojumpWindowsTestPromptCalls = 0
    $global:AutojumpWindowsTestObservedExitCode = $null
    $global:AutojumpWindowsTestCalls = [System.Collections.Generic.List[object]]::new()
    $global:AutojumpWindowsTestEvents = [System.Collections.Generic.List[string]]::new()
    function global:prompt {
        $global:AutojumpWindowsTestObservedExitCode = $global:LASTEXITCODE
        $global:AutojumpWindowsTestPromptCalls++
        $global:AutojumpWindowsTestEvents.Add('original')
        $global:LASTEXITCODE = 19
        'posh-git 模拟 [main +1 ~2 -0] '
        '> '
    }
    $testOriginalPrompt = $function:prompt
    . $integrationPath -ExecutablePath $ExecutablePath
    $installedPrompt = $function:prompt
    function Invoke-Item {
        param([string]$LiteralPath)
        $script:openedPaths.Add($LiteralPath)
    }

    Set-Location -LiteralPath $start
    $env:AUTOJUMP_WINDOWS_DATA_DIR = $emptyDirectory
    foreach ($wrapper in @('j', 'jc', 'jo', 'jco')) {
        & $wrapper 'no-match-928731'
        Assert-Location $start "$wrapper with empty data does not navigate"
        & $wrapper
        Assert-Location $start "$wrapper without keywords and empty data does not navigate"
    }
    Assert-Equal 0 $openedPaths.Count 'Empty data never opens Explorer'
    $env:AUTOJUMP_WINDOWS_DATA_DIR = $dataDirectory
    foreach ($directory in @($start, $group, $quoted, $multi, $other, $outside, $dash)) {
        Assert-Equal 0 @(Invoke-TestCli -Arguments @('--add', $directory)).Count '--add is silent'
    }

    $beforeWeight = Get-DirectoryWeight $quoted
    j 'alpha' '单引号'
    Assert-Location $quoted 'j navigates to a literal Unicode path with quotes, spaces, brackets and parentheses'
    Assert-Equal $beforeWeight (Get-DirectoryWeight $quoted) 'Querying does not increase weight'
    Set-Location -LiteralPath $group
    jc 'alpha' 'beta'
    Assert-Location $multi 'jc limits the query to descendants'
    Set-Location -LiteralPath $start
    jo 'alpha' '单引号'
    Assert-Equal $quoted $openedPaths[$openedPaths.Count - 1] 'jo opens the exact literal path'
    Assert-Location $start 'jo does not change location'
    Set-Location -LiteralPath $group
    jco 'alpha' 'beta'
    Assert-Equal $multi $openedPaths[$openedPaths.Count - 1] 'jco opens only a descendant'
    Assert-Location $group 'jco does not change location'
    $openedCount = $openedPaths.Count
    foreach ($wrapper in @('j', 'jc', 'jo', 'jco')) {
        & $wrapper 'no-match-928731'
        Assert-Location $group "$wrapper with no match does not navigate"
    }
    Assert-Equal $openedCount $openedPaths.Count 'No match never opens Explorer'
    jc '外部'
    jco '外部'
    Assert-Location $group 'Child wrappers cannot use an outside match'
    Assert-Equal $openedCount $openedPaths.Count 'jco cannot open an outside match'
    j -- '-leading'
    Assert-Location $dash 'j -- accepts a leading hyphen keyword'
    $terminatorCases = @(
        "j alpha; j -- '-leading'",
        "& 'j' -- '-leading'",
        "Write-Output ignored | j -- '-leading'",
        "& { j -- '-leading' }",
        "`$keywords = @('-leading'); j -- @keywords",
        @'
j -- `
    '-leading'
'@
    )
    foreach ($code in $terminatorCases) {
        Set-Location -LiteralPath $group
        & ([scriptblock]::Create($code))
        Assert-Location $dash 'Literal option terminators survive pipelines, multiline commands and splatting'
    }
    Set-Location -LiteralPath $group
    $quotedKeyword = '"alpha"'
    foreach ($wrapper in @('j', 'jc', 'jo', 'jco')) {
        & $wrapper -- $quotedKeyword
        Assert-Location $group "$wrapper preserves literal double quotes instead of matching alpha"
    }
    Assert-Equal $openedCount $openedPaths.Count 'Quoted keywords do not open unquoted matches'
    Assert-Equal '.' (@(autojump-windows -- $quotedKeyword) -join '') 'CLI wrapper preserves literal double quotes'
    Assert-Equal 0 @(Get-TestCompletions 'j ''"alpha"''').Count 'Completion preserves literal double quotes'
    foreach ($keyword in @('x" --version', 'x" --help', 'no-match-928731" beta', 'x\" --version')) {
        Assert-Equal '.' (@(autojump-windows -- $keyword) -join '') 'Embedded quotes cannot inject native command options'
        foreach ($wrapper in @('j', 'jc', 'jo', 'jco')) {
            Set-Location -LiteralPath $group
            Assert-Equal 0 @(& $wrapper -- $keyword).Count 'Quoted keywords do not become option output'
            Assert-Location $group 'Quoted keywords do not navigate to unquoted matches'
        }
    }
    Assert-Equal $openedCount $openedPaths.Count 'Embedded quotes cannot open an unquoted match'
    Assert-Equal '.' (@(autojump-windows -- --help '--') -join '') 'A literal -- argument does not hide the leading option terminator'
    Set-Location -LiteralPath $group
    j -- --help '--'
    Assert-Location $group 'Leading option terminator prevents help from being treated as an option'
    j ($quoted + '\')
    Assert-Location $quoted 'Native arguments preserve trailing separators in paths with spaces'
    Set-Location -LiteralPath $group
    $beforeWeight = Get-DirectoryWeight $group
    try { $null = autojump-windows --increase '' 2>&1 } catch {}
    Assert-Equal 1 $global:LASTEXITCODE 'Empty native arguments are not dropped into a default weight increase'
    Assert-Equal $beforeWeight (Get-DirectoryWeight $group) 'Invalid empty weight arguments do not modify history'

    Set-Location -LiteralPath $start
    $cliOutput = @(autojump-windows -- '-leading')
    Assert-Equal $dash ($cliOutput -join '') 'CLI wrapper preserves the option terminator'
    Assert-Location $start 'CLI wrapper prints the directory without navigating'
    Assert-True ((@(autojump-windows --version) -join '').StartsWith('autojump-windows ')) 'CLI wrapper prints the version'
    $beforeWeight = Get-DirectoryWeight $start
    foreach ($iteration in 1..3) {
        $global:LASTEXITCODE = 71
        $text = @(prompt)
        $afterPromptExitCode = $global:LASTEXITCODE
        Assert-Equal 2 $text.Count 'Prompt preserves separate output objects'
        Assert-Equal 'posh-git 模拟 [main +1 ~2 -0] > ' ($text -join '') 'Prompt preserves posh-git text'
        Assert-Equal 71 $global:AutojumpWindowsTestObservedExitCode 'Original prompt sees the previous native exit code'
        Assert-Equal 71 $afterPromptExitCode 'Recording and original prompt do not change LASTEXITCODE'
        $afterWeight = Get-DirectoryWeight $start
        Assert-True ($afterWeight -gt $beforeWeight) 'Every prompt records weight even without changing directory'
        $beforeWeight = $afterWeight
    }
    Assert-Equal 3 $global:AutojumpWindowsTestPromptCalls 'Original prompt runs once per prompt'
    $beforeWeight = Get-DirectoryWeight $start
    $null = j -i 2
    Assert-True ((Get-DirectoryWeight $start) -gt $beforeWeight) '-i forwards its integer'
    $beforeWeight = Get-DirectoryWeight $start
    $null = jo --increase 2
    Assert-True ((Get-DirectoryWeight $start) -gt $beforeWeight) '--increase forwards its integer'
    $beforeWeight = Get-DirectoryWeight $start
    $null = jc -d 1
    Assert-True ((Get-DirectoryWeight $start) -lt $beforeWeight) '-d forwards its integer'
    $beforeWeight = Get-DirectoryWeight $start
    $null = jco --decrease 1
    Assert-True ((Get-DirectoryWeight $start) -lt $beforeWeight) '--decrease forwards its integer'
    foreach ($wrapper in @('j', 'jc', 'jo', 'jco')) {
        foreach ($option in @('--help', '--version', '-s', '--stat', '--purge')) {
            $null = & $wrapper $option
            Assert-Location $start "$wrapper $option does not navigate"
        }
        $null = & $wrapper --complete alpha
        Assert-Location $start "$wrapper --complete does not navigate"
    }
    Assert-Equal $openedCount $openedPaths.Count 'Options never open Explorer'

    Set-Location -LiteralPath $group
    $global:LASTEXITCODE = 81
    $matches = @(Get-TestCompletions 'j alpha')
    Assert-Equal 81 $global:LASTEXITCODE 'Completion preserves LASTEXITCODE'
    Assert-Completion $matches $quoted 'j Tab completion escapes single quotes'
    Assert-Completion @(Get-TestCompletions 'jo alpha') $quoted 'jo has real Tab completion'
    $matches = @(Get-TestCompletions 'j alpha beta')
    Assert-Completion $matches $multi 'Tab includes both constant keywords'
    Assert-Completion $matches $outside 'Global Tab includes outside matches'
    Assert-NoCompletion $matches $quoted 'Multi-keyword Tab filters nonmatching paths'
    Assert-Completion @(Get-TestCompletions "j 'alpha' beta") $multi 'Quoted prior constants are decoded'
    Assert-Completion @(Get-TestCompletions "j 'alpha'") $quoted 'Quoted current words are decoded'
    $matches = @(Get-TestCompletions 'jc alpha')
    Assert-Completion $matches $quoted 'jc Tab includes descendants'
    Assert-NoCompletion $matches $outside 'jc Tab excludes outside paths'
    $matches = @(Get-TestCompletions 'jc alpha beta')
    Assert-Completion $matches $multi 'jc Tab uses multiple keywords'
    Assert-NoCompletion $matches $outside 'Multi-keyword child Tab remains restricted'
    Assert-Completion @(Get-TestCompletions 'jco alpha beta') $multi 'jco has child Tab completion'
    Assert-Completion @(Get-TestCompletions 'j ') $dash 'Tab includes leading-hyphen directories as quoted absolute paths'
    Assert-Location $group 'Tab completion never changes location'
    Assert-Equal $openedCount $openedPaths.Count 'Tab completion never opens Explorer'
    foreach ($command in @('j', 'jc', 'jo', 'jco')) {
        foreach ($target in @(@{Keyword='beta';Path=$multi}, @{Keyword="'单引号'";Path=$quoted})) {
            Set-Location -LiteralPath $group
            $line = "$command alpha $($target.Keyword)"
            $completion = TabExpansion2 -inputScript $line -cursorColumn $line.Length
            $selected = @($completion.CompletionMatches | Where-Object { $_.ListItemText -ceq $target.Path })
            Assert-Equal 1 $selected.Count "$command has the selected multi-keyword completion"
            $completedLine = $line.Remove($completion.ReplacementIndex, $completion.ReplacementLength).Insert($completion.ReplacementIndex, $selected[0].CompletionText)
            & ([scriptblock]::Create($completedLine))
            if ($command -eq 'jo' -or $command -eq 'jco') {
                Assert-Equal $target.Path $openedPaths[$openedPaths.Count - 1] "$command executes the exact selected completion"
                Assert-Location $group "$command completion execution does not navigate"
            } else {
                Assert-Location $target.Path "$command executes the exact selected completion"
            }
        }
    }
    Set-Location -LiteralPath $group
    $openedCount = $openedPaths.Count
    $statBefore = @(Invoke-TestCli -Arguments @('--stat')) -join "`n"
    Set-Location Env:\
    $global:LASTEXITCODE = 83
    $text = @(prompt)
    $afterPromptExitCode = $global:LASTEXITCODE
    Assert-Equal 83 $afterPromptExitCode 'Non-FileSystem prompt preserves LASTEXITCODE'
    Assert-Equal 'posh-git 模拟 [main +1 ~2 -0] > ' ($text -join '') 'Non-FileSystem prompt preserves text'
    Set-Location -LiteralPath $group
    Assert-Equal $statBefore (@(Invoke-TestCli -Arguments @('--stat')) -join "`n") 'Non-FileSystem prompt does not write the database'

    function global:Invoke-AutojumpWindowsTestCli {
        $global:AutojumpWindowsTestCalls.Add([object]@($args))
        $global:LASTEXITCODE = 0
        if ($args.Count -gt 0 -and $args[0] -eq '--add') {
            $global:AutojumpWindowsTestEvents.Add('add')
            return
        }
        $global:AutojumpWindowsTestOutputPath
    }
    $global:AutojumpWindowsTestOutputPath = $quoted
    . $integrationPath -ExecutablePath Invoke-AutojumpWindowsTestCli
    . $integrationPath -ExecutablePath Invoke-AutojumpWindowsTestCli
    function global:Update-AutojumpWindowsLocation {
        param([string]$Directory)
        Invoke-AutojumpWindowsTestCli --add $Directory
    }
    Assert-True ([object]::ReferenceEquals($installedPrompt, $function:prompt)) 'Repeated loads retain the same wrapper'
    Assert-True ([object]::ReferenceEquals($testOriginalPrompt, $global:AutojumpWindowsOriginalPrompt)) 'Repeated loads retain the original prompt'
    $global:AutojumpWindowsTestCalls.Clear()
    $global:AutojumpWindowsTestEvents.Clear()
    $promptCalls = $global:AutojumpWindowsTestPromptCalls
    $null = prompt
    Assert-Equal ($promptCalls + 1) $global:AutojumpWindowsTestPromptCalls 'Reload does not double-run the original prompt'
    Assert-Equal 1 $global:AutojumpWindowsTestCalls.Count 'Reload does not double-record a prompt'
    Assert-Equal ('--add|' + $group) ($global:AutojumpWindowsTestCalls[0] -join '|') 'Prompt records the absolute provider path'
    Assert-Equal 'original|add' ($global:AutojumpWindowsTestEvents -join '|') 'Original prompt runs before recording'
    Set-Location Env:\
    $global:AutojumpWindowsTestCalls.Clear()
    $null = prompt
    Assert-Equal 0 $global:AutojumpWindowsTestCalls.Count 'Non-FileSystem prompt does not invoke the executable'
    Set-Location -LiteralPath $group
    $optionCases = @(
        @{ Arguments = @('-i') }, @{ Arguments = @('-i', '3') }, @{ Arguments = @('--increase', '3') },
        @{ Arguments = @('-d') }, @{ Arguments = @('-d', '2') }, @{ Arguments = @('--decrease', '2') },
        @{ Arguments = @('-s') }, @{ Arguments = @('--stat') }, @{ Arguments = @('--purge') },
        @{ Arguments = @('--help') }, @{ Arguments = @('--version') }, @{ Arguments = @('--complete', 'alpha') },
        @{ Arguments = @('--child', 'alpha') }, @{ Arguments = @('--add', $quoted) },
        @{ Arguments = @('alpha', '--unknown-option', 'value') }
    )
    foreach ($wrapper in @('j', 'jc', 'jo', 'jco')) {
        foreach ($case in $optionCases) {
            $global:AutojumpWindowsTestCalls.Clear()
            $arguments = $case.Arguments
            $output = @(& $wrapper @arguments)
            Assert-Equal 1 $global:AutojumpWindowsTestCalls.Count "$wrapper forwards one CLI call"
            Assert-Equal ($arguments -join '|') ($global:AutojumpWindowsTestCalls[0] -join '|') "$wrapper forwards every option unchanged"
            Assert-Location $group "$wrapper does not navigate for any option"
            if ($arguments[0] -ne '--add') { Assert-Equal $quoted ($output -join '') "$wrapper preserves option stdout" }
        }
    }
    Assert-Equal $openedCount $openedPaths.Count 'No option can open Explorer even if CLI stdout is a valid path'
    $forwardingCases = @(
        @{ Code = "j alpha -- '-leading'"; Expected = 'alpha|--|-leading' },
        @{ Code = "`$tail = @('beta', '-leading'); j alpha -- @tail"; Expected = 'alpha|--|beta|-leading' },
        @{ Code = "`$head = @('alpha', 'beta'); j @head -- '-leading'"; Expected = 'alpha|beta|--|-leading' }
    )
    foreach ($case in $forwardingCases) {
        Set-Location -LiteralPath $group
        $global:AutojumpWindowsTestCalls.Clear()
        & ([scriptblock]::Create($case.Code))
        Assert-Equal 1 $global:AutojumpWindowsTestCalls.Count 'Option terminator forwarding invokes the backend once'
        Assert-Equal $case.Expected ($global:AutojumpWindowsTestCalls[0] -join '|') 'Option terminator retains its position with multiple keywords and splatting'
    }
    Set-Location -LiteralPath $group
    $global:AutojumpWindowsTestCalls.Clear()
    $ambiguousRejected = $false
    try {
        & ([scriptblock]::Create("`$head = @('alpha', 'beta'); `$tail = @('-leading', 'gamma'); j @head -- @tail"))
    } catch {
        $ambiguousRejected = $_.Exception.Message.Contains('Cannot locate --')
    }
    Assert-Equal $true $ambiguousRejected 'Ambiguous splatted terminator positions are rejected'
    Assert-Equal 0 $global:AutojumpWindowsTestCalls.Count 'Ambiguous argument lists never reach the backend'
    Assert-Location $group 'Ambiguous splatting does not navigate'
    $global:AutojumpWindowsTestAstExecuted = $false
    $global:AutojumpWindowsTestCalls.Clear()
    $null = Get-TestCompletions 'j $($global:AutojumpWindowsTestAstExecuted = $true; "alpha") beta'
    Assert-Equal $false $global:AutojumpWindowsTestAstExecuted 'Completion does not execute an argument AST'
    Assert-Equal 0 $global:AutojumpWindowsTestCalls.Count 'Dynamic previous arguments are not sent to the CLI'
    $global:AutojumpWindowsTestCalls.Clear()
    $null = Get-TestCompletions 'j $env:AUTOJUMP_WINDOWS_DATA_DIR beta'
    Assert-Equal 0 $global:AutojumpWindowsTestCalls.Count 'Variable arguments are not evaluated for completion'

    $global:AutojumpWindowsTestFailures = 0
    function global:Invoke-AutojumpWindowsTestFailure {
        $global:AutojumpWindowsTestFailures++
        throw 'Expected recording error'
    }
    . $integrationPath -ExecutablePath Invoke-AutojumpWindowsTestFailure
    function global:Update-AutojumpWindowsLocation { Invoke-AutojumpWindowsTestFailure }
    $global:LASTEXITCODE = 97
    $text = @(prompt 2>&1)
    $afterPromptExitCode = $global:LASTEXITCODE
    Assert-Equal 1 $global:AutojumpWindowsTestFailures 'Recording errors are attempted once'
    Assert-Equal 97 $afterPromptExitCode 'Recording errors preserve LASTEXITCODE'
    Assert-Equal 2 $text.Count 'Recording errors do not pollute prompt output or stderr'
    Assert-Equal 'posh-git 模拟 [main +1 ~2 -0] > ' ($text -join '') 'Recording errors preserve original prompt text'
    "PASS: $assertions assertions"
} finally {
    Set-Location -LiteralPath $originalLocation
    $env:AUTOJUMP_WINDOWS_DATA_DIR = $originalDataDirectory
    $env:AUTOJUMP_WINDOWS_EXE = $originalExecutable
    $env:PATH = $originalPath
    foreach ($name in $functionNames) {
        if ($null -ne $savedFunctions[$name]) {
            Set-Item -LiteralPath "Function:global:$name" -Value $savedFunctions[$name]
        } else {
            Remove-Item -LiteralPath "Function:$name" -Force -ErrorAction SilentlyContinue
        }
    }
    if ([System.IO.Directory]::Exists($tempRoot)) { [System.IO.Directory]::Delete($tempRoot, $true) }
    $ErrorActionPreference = $originalErrorActionPreference
    $PSNativeCommandUseErrorActionPreference = $originalNativeErrorPreference
    [Console]::OutputEncoding = $originalEncoding
    foreach ($name in $variableNames) {
        if ($null -ne $savedVariables[$name]) {
            Set-Variable -Name $name -Scope Global -Value $savedVariables[$name].Value
        } else {
            Remove-Variable -Name $name -Scope Global -ErrorAction SilentlyContinue
        }
    }
}
