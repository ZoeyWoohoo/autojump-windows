param(
    [string]$ExecutablePath = "$PSScriptRoot\..\dist\autojump-windows.exe",
    [int]$Samples = 30,
    [int]$DirectoryCount = 5000,
    [string]$BaselineScriptPath = ''
)

$ErrorActionPreference = 'Stop'
$ExecutablePath = [IO.Path]::GetFullPath($ExecutablePath)
$integration = [IO.Path]::GetFullPath("$PSScriptRoot\..\dist\autojump-windows-init.ps1")
if (-not [IO.File]::Exists($integration)) { throw 'Build dist with scripts/build.ps1 before benchmarking the installed integration.' }
$root = [IO.Path]::Combine([IO.Path]::GetTempPath(), 'autojump-windows-benchmark-' + [guid]::NewGuid().ToString('N'))
$oldData = $env:AUTOJUMP_WINDOWS_DATA_DIR
$oldLocation = $ExecutionContext.SessionState.Path.CurrentLocation.ProviderPath
$functionNames = @('prompt', 'j', 'jc', 'jo', 'jco', 'autojump-windows', 'Invoke-AutojumpWindows', 'Invoke-AutojumpWindowsBackend',
    'Get-AutojumpWindowsConstantArgument', 'Update-AutojumpWindowsLocation')
$savedFunctions = @{}
foreach ($name in $functionNames) {
    $item = Get-Item -LiteralPath "Function:$name" -ErrorAction SilentlyContinue
    $savedFunctions[$name] = if ($null -ne $item) { $item.ScriptBlock } else { $null }
}
$variableNames = @('AutojumpWindowsExecutablePath', 'AutojumpWindowsOriginalPrompt', 'AutojumpWindowsPromptWrapper', 'LASTEXITCODE')
$savedVariables = @{}
foreach ($name in $variableNames) {
    $variable = $ExecutionContext.SessionState.PSVariable.Get($name)
    $savedVariables[$name] = if ($null -ne $variable) { @{ Value = $variable.Value } } else { $null }
}
$oldEncoding = [Console]::OutputEncoding
$oldPath = $env:PATH
[void][IO.Directory]::CreateDirectory($root)

function Invoke-FreshPowerShell {
    param([string]$Code)
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.Arguments = '-NoLogo -NoProfile -NonInteractive -EncodedCommand ' + [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($Code))
    $process = [Diagnostics.Process]::Start($start)
    try {
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        $process.WaitForExit()
        $output = $stdout.GetAwaiter().GetResult()
        $errorOutput = $stderr.GetAwaiter().GetResult()
        if ($process.ExitCode -ne 0) { throw $errorOutput }
        $output | ConvertFrom-Json
    } finally { $process.Dispose() }
}

function Get-Summary {
    param([string]$Name, [double[]]$Values)
    $sorted = @($Values | Sort-Object)
    [pscustomobject]@{
        Name = $Name
        Samples = $sorted.Count
        MedianMs = [math]::Round($sorted[[int][math]::Floor($sorted.Count / 2)], 2)
        P95Ms = [math]::Round($sorted[[int][math]::Ceiling($sorted.Count * 0.95) - 1], 2)
        MaxMs = [math]::Round($sorted[-1], 2)
    }
}

try {
    $env:PATH = [IO.Path]::GetDirectoryName($integration) + ';' + [IO.Path]::GetDirectoryName($ExecutablePath) + ';' + $oldPath
    $env:AUTOJUMP_WINDOWS_DATA_DIR = "$root\data"
    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
    $records = [Text.StringBuilder]::new()
    for ($index = 0; $index -lt $DirectoryCount; $index++) {
        [void]$records.AppendLine("$($index + 1)`t$root\project-$index")
    }
    $targetName = 'project-' + ($DirectoryCount - 1)
    $targetPath = "$root\$targetName"
    [void][IO.Directory]::CreateDirectory($targetPath)
    [IO.File]::WriteAllText("$root\import.txt", $records.ToString(), [Text.UTF8Encoding]::new($false))
    & $ExecutablePath --import "$root\import.txt" >$null
    if ($LASTEXITCODE -ne 0) { throw 'Benchmark data import failed.' }
    $startup = [Collections.Generic.List[double]]::new()
    $firstPrompt = [Collections.Generic.List[double]]::new()
    $startupIncrement = [Collections.Generic.List[double]]::new()
    $coldQuery = [Collections.Generic.List[double]]::new()
    $query = [Collections.Generic.List[double]]::new()
    $complete = [Collections.Generic.List[double]]::new()
    $record = [Collections.Generic.List[double]]::new()
    $prompt = [Collections.Generic.List[double]]::new()
    $jump = [Collections.Generic.List[double]]::new()
    $tab = [Collections.Generic.List[double]]::new()
    $quotedIntegration = $integration.Replace("'", "''")
    $quotedExecutable = $ExecutablePath.Replace("'", "''")
    $quotedRoot = $root.Replace("'", "''")
    $profilePrelude = ''
    if ($BaselineScriptPath) {
        $profileText = [IO.File]::ReadAllText([IO.Path]::GetFullPath($BaselineScriptPath))
        $encodedProfile = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($profileText))
        $profilePrelude = ". ([scriptblock]::Create([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('$encodedProfile')))); `$null = prompt"
    }
    for ($sample = 0; $sample -lt $Samples; $sample++) {
        $code = @"
`$ErrorActionPreference = 'Stop'
`$env:AUTOJUMP_WINDOWS_DATA_DIR = '$quotedRoot\data'
function global:prompt { 'PS> ' }
$profilePrelude
`$timer = [Diagnostics.Stopwatch]::StartNew()
`$null = prompt
`$timer.Stop()
`$baseline = `$timer.Elapsed.TotalMilliseconds
`$timer.Restart()
. '$quotedIntegration' -ExecutablePath '$quotedExecutable'
`$timer.Stop()
`$load = `$timer.Elapsed.TotalMilliseconds
`$timer.Restart()
`$null = prompt
`$timer.Stop()
`$first = `$timer.Elapsed.TotalMilliseconds
`$timer.Restart()
`$result = & '$quotedExecutable' '$targetName'
`$timer.Stop()
if (`$LASTEXITCODE -ne 0 -or `$result -ne '$quotedRoot\$targetName') { throw 'Cold query returned an incorrect directory.' }
[pscustomobject]@{LoadMs=`$load;FirstPromptMs=`$first;StartupIncrementMs=(`$load + `$first - `$baseline);ColdQueryMs=`$timer.Elapsed.TotalMilliseconds} | ConvertTo-Json -Compress
"@
        $result = Invoke-FreshPowerShell $code
        $startup.Add($result.LoadMs)
        $firstPrompt.Add($result.FirstPromptMs)
        $startupIncrement.Add($result.StartupIncrementMs)
        $coldQuery.Add($result.ColdQueryMs)
    }
    . $integration -ExecutablePath $ExecutablePath
    Set-Location -LiteralPath $root
    $null = prompt
    $completionLine = "j $targetName"
    $null = TabExpansion2 $completionLine $completionLine.Length
    for ($sample = 0; $sample -lt $Samples; $sample++) {
        $timer = [Diagnostics.Stopwatch]::StartNew()
        & $ExecutablePath --add $root >$null
        $timer.Stop()
        $record.Add($timer.Elapsed.TotalMilliseconds)
        $timer.Restart()
        $result = & $ExecutablePath $targetName
        $timer.Stop()
        if ($LASTEXITCODE -ne 0 -or $result -ne "$root\$targetName") { throw 'Benchmark query returned an incorrect directory.' }
        $query.Add($timer.Elapsed.TotalMilliseconds)
        $timer.Restart()
        $null = & $ExecutablePath --complete $targetName
        $timer.Stop()
        $complete.Add($timer.Elapsed.TotalMilliseconds)
        $timer.Restart()
        $null = prompt
        $timer.Stop()
        $prompt.Add($timer.Elapsed.TotalMilliseconds)
        Set-Location -LiteralPath $root
        $timer.Restart()
        j $targetName
        $timer.Stop()
        if ($ExecutionContext.SessionState.Path.CurrentLocation.ProviderPath -ne "$root\$targetName") { throw 'Benchmark j did not navigate.' }
        $jump.Add($timer.Elapsed.TotalMilliseconds)
        Set-Location -LiteralPath $root
        $timer.Restart()
        $result = TabExpansion2 $completionLine $completionLine.Length
        $timer.Stop()
        if ($result.CompletionMatches.Count -lt 1) { throw 'Benchmark Tab returned no completions.' }
        $tab.Add($timer.Elapsed.TotalMilliseconds)
    }
    $longHistory = [Collections.Generic.List[double]]::new()
    $longData = "$root\long-data"
    [void][IO.Directory]::CreateDirectory($longData)
    $journal = [Text.StringBuilder]::new()
    for ($visit = 0; $visit -lt 50000; $visit++) { [void]$journal.AppendLine("A`t10`t$targetPath") }
    $journalText = $journal.ToString()
    $env:AUTOJUMP_WINDOWS_DATA_DIR = $longData
    for ($sample = 0; $sample -lt $Samples; $sample++) {
        [IO.File]::WriteAllText("$longData\history.log", $journalText, [Text.UTF8Encoding]::new($false))
        $timer = [Diagnostics.Stopwatch]::StartNew()
        $result = & $ExecutablePath $targetName
        $timer.Stop()
        if ($LASTEXITCODE -ne 0 -or $result -ne $targetPath) { throw 'Long-history query returned an incorrect directory.' }
        if ([IO.FileInfo]::new("$longData\history.log").Length -ge $journalText.Length) { throw 'Long history was not compacted.' }
        $longHistory.Add($timer.Elapsed.TotalMilliseconds)
    }
    $summaries = @(
        Get-Summary 'ScriptLoadFreshProcess' $startup.ToArray()
        Get-Summary 'FirstPromptFreshProcess' $firstPrompt.ToArray()
        Get-Summary 'StartupThroughFirstPromptIncrement' $startupIncrement.ToArray()
        Get-Summary 'ColdQueryFreshProcess' $coldQuery.ToArray()
        Get-Summary 'RecordIncludingProcessStartup' $record.ToArray()
        Get-Summary 'QueryIncludingProcessStartup' $query.ToArray()
        Get-Summary 'CompleteIncludingProcessStartup' $complete.ToArray()
        Get-Summary 'PromptIncludingRecord' $prompt.ToArray()
        Get-Summary 'jIncludingSetLocation' $jump.ToArray()
        Get-Summary 'TabExpansion2' $tab.ToArray()
        Get-Summary 'QueryAndCompactionAfter50000Visits' $longHistory.ToArray()
    )
    $summaries | ConvertTo-Json
} finally {
    $env:AUTOJUMP_WINDOWS_DATA_DIR = $oldData
    [Console]::OutputEncoding = $oldEncoding
    $env:PATH = $oldPath
    Set-Location -LiteralPath $oldLocation
    foreach ($name in $functionNames) {
        if ($null -ne $savedFunctions[$name]) {
            Set-Item -LiteralPath "Function:global:$name" -Value $savedFunctions[$name]
        } else {
            Remove-Item -LiteralPath "Function:$name" -Force -ErrorAction SilentlyContinue
        }
    }
    [IO.Directory]::Delete($root, $true)
    foreach ($name in $variableNames) {
        if ($null -ne $savedVariables[$name]) {
            Set-Variable -Name $name -Scope Global -Value $savedVariables[$name].Value
        } else {
            Remove-Variable -Name $name -Scope Global -ErrorAction SilentlyContinue
        }
    }
}
