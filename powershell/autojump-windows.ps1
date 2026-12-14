#requires -Version 5.1
param(
    [string]$ExecutablePath = $(if ($env:AUTOJUMP_WINDOWS_EXE) { $env:AUTOJUMP_WINDOWS_EXE } else { "$PSScriptRoot\autojump-windows.exe" })
)

$global:AutojumpWindowsExecutablePath = $ExecutablePath
if ([Console]::OutputEncoding.CodePage -ne 65001) {
    [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
}

function global:Invoke-AutojumpWindowsBackend {
    param([object[]]$Arguments)

    $nativeArgumentMode = $ExecutionContext.SessionState.PSVariable.Get('PSNativeCommandArgumentPassing')
    $legacyNative = $global:AutojumpWindowsExecutablePath.EndsWith('.exe', [StringComparison]::OrdinalIgnoreCase) -and
        ($null -eq $nativeArgumentMode -or $nativeArgumentMode.Value -eq 'Legacy')
    $requiresQuoting = $legacyNative -and (@($Arguments | Where-Object {
        $text = [string]$_
        $text.Length -eq 0 -or $text.Contains('"') -or $text.EndsWith('\')
    }).Count -gt 0)
    if (-not $legacyNative -or -not $requiresQuoting) {
        & $global:AutojumpWindowsExecutablePath @Arguments
        $global:LASTEXITCODE = $LASTEXITCODE
        return
    }

    $quotedArguments = foreach ($argument in $Arguments) {
        $text = [regex]::Replace([string]$argument, '(\\*)"', '$1$1\"')
        '"' + [regex]::Replace($text, '(\\+)$', '$1$1') + '"'
    }
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $global:AutojumpWindowsExecutablePath
    $start.Arguments = $quotedArguments -join ' '
    $start.WorkingDirectory = $ExecutionContext.SessionState.Path.CurrentFileSystemLocation.ProviderPath
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
    $start.StandardErrorEncoding = [Text.UTF8Encoding]::new($false)
    $process = [Diagnostics.Process]::Start($start)
    try {
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        $process.WaitForExit()
        $global:LASTEXITCODE = $process.ExitCode
        $reader = [IO.StringReader]::new($stdout.GetAwaiter().GetResult())
        try {
            while ($null -ne ($line = $reader.ReadLine())) { $line }
        } finally { $reader.Dispose() }
        $errorOutput = $stderr.GetAwaiter().GetResult()
        if ($errorOutput.Length -gt 0) { Write-Error $errorOutput.TrimEnd() }
    } finally { $process.Dispose() }
}

function global:Invoke-AutojumpWindows {
    param([bool]$Child, [bool]$Open, [object[]]$Arguments, [System.Management.Automation.InvocationInfo]$Invocation, [switch]$OutputOnly)

    if ($Arguments.Count -gt 0) {
        $frames = @(Get-PSCallStack)
        for ($frameIndex = 0; $frameIndex -lt $frames.Count - 1; $frameIndex++) {
            if (-not [object]::ReferenceEquals($frames[$frameIndex].InvocationInfo, $Invocation)) { continue }
            $source = $frames[$frameIndex + 1].Position.StartScriptPosition.GetFullScript()
            $tokens = $null
            $parseErrors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseInput($source, [ref]$tokens, [ref]$parseErrors)
            $command = $ast.Find({
                param($node)
                $node -is [System.Management.Automation.Language.CommandAst] -and
                    $node.Extent.StartLineNumber -eq $Invocation.ScriptLineNumber -and
                    $node.Extent.StartColumnNumber -eq $Invocation.OffsetInLine
            }, $true)
            if ($null -ne $command) {
                for ($index = 1; $index -lt $command.CommandElements.Count; $index++) {
                    $element = $command.CommandElements[$index]
                    if ($element -is [System.Management.Automation.Language.CommandParameterAst] -and $element.Extent.Text -eq '--') {
                        $prefixIsSplatted = $false
                        for ($prefixIndex = 1; $prefixIndex -lt $index; $prefixIndex++) {
                            $prefix = $command.CommandElements[$prefixIndex]
                            if ($prefix -is [System.Management.Automation.Language.VariableExpressionAst] -and $prefix.Splatted) {
                                $prefixIsSplatted = $true
                                break
                            }
                        }
                        if ($prefixIsSplatted) {
                            for ($suffixIndex = $index + 1; $suffixIndex -lt $command.CommandElements.Count; $suffixIndex++) {
                                $suffix = $command.CommandElements[$suffixIndex]
                                if ($suffix -is [System.Management.Automation.Language.VariableExpressionAst] -and $suffix.Splatted) {
                                    throw 'Cannot locate -- between two splatted argument lists. Include -- in a single argument array instead.'
                                }
                            }
                        }
                        $offset = if ($prefixIsSplatted) { $Arguments.Count - ($command.CommandElements.Count - $index - 1) } else { $index - 1 }
                        if ($offset -ge 0 -and $offset -le $Arguments.Count) {
                            $forwarded = [System.Collections.Generic.List[object]]::new()
                            $forwarded.AddRange($Arguments)
                            $forwarded.Insert($offset, '--')
                            $Arguments = $forwarded.ToArray()
                        }
                        break
                    }
                }
            }
            break
        }
    }

    if ($OutputOnly) {
        Invoke-AutojumpWindowsBackend -Arguments $Arguments
        return
    }

    foreach ($argument in $Arguments) {
        $text = [string]$argument
        if ($text -eq '--') { break }
        if ($text.StartsWith('-')) {
            Invoke-AutojumpWindowsBackend -Arguments $Arguments
            return
        }
    }

    $queryArguments = @()
    if ($Child) { $queryArguments += '--child' }
    $queryArguments += $Arguments
    $paths = @(Invoke-AutojumpWindowsBackend -Arguments $queryArguments)
    if ($LASTEXITCODE -ne 0 -or $paths.Count -ne 1) { return }
    $path = [string]$paths[0]
    if ([string]::IsNullOrWhiteSpace($path) -or $path -eq '.') { return }
    if ($Open) {
        Invoke-Item -LiteralPath $path
    } else {
        Set-Location -LiteralPath $path
    }
}

function global:autojump-windows { Invoke-AutojumpWindows -Arguments $args -Invocation $MyInvocation -OutputOnly }

function global:j { Invoke-AutojumpWindows -Child $false -Open $false -Arguments $args -Invocation $MyInvocation }
function global:jc { Invoke-AutojumpWindows -Child $true -Open $false -Arguments $args -Invocation $MyInvocation }
function global:jo { Invoke-AutojumpWindows -Child $false -Open $true -Arguments $args -Invocation $MyInvocation }
function global:jco { Invoke-AutojumpWindows -Child $true -Open $true -Arguments $args -Invocation $MyInvocation }

function global:Get-AutojumpWindowsConstantArgument {
    param([System.Management.Automation.Language.CommandElementAst]$Element)

    if ($Element -is [System.Management.Automation.Language.StringConstantExpressionAst] -or
        $Element -is [System.Management.Automation.Language.ConstantExpressionAst]) {
        return [string]$Element.Value
    }
    if ($Element -is [System.Management.Automation.Language.ExpandableStringExpressionAst] -and
        $Element.NestedExpressions.Count -eq 0) {
        return $Element.Value
    }
    if ($Element -is [System.Management.Automation.Language.CommandParameterAst]) {
        return $Element.Extent.Text
    }
    return $null
}

Register-ArgumentCompleter -Native -CommandName j, jc, jo, jco -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    $commandName = $commandAst.GetCommandName()
    $savedExitCode = $global:LASTEXITCODE
    try {
        $ErrorActionPreference = 'Stop'
        $PSNativeCommandUseErrorActionPreference = $false
        $keywords = [System.Collections.Generic.List[string]]::new()
        $literalArguments = $false
        $currentWord = ''
        $currentFound = $false
        for ($index = 1; $index -lt $commandAst.CommandElements.Count; $index++) {
            $element = $commandAst.CommandElements[$index]
            if ($element.Extent.StartOffset -ge $cursorPosition) { break }
            $value = Get-AutojumpWindowsConstantArgument -Element $element
            if ($null -eq $value) { return }
            if ($wordToComplete.Length -gt 0 -and $element.Extent.EndOffset -ge $cursorPosition) {
                $currentWord = $value
                $currentFound = $true
                break
            }
            if (-not $literalArguments -and $value -eq '--') {
                $literalArguments = $true
            } elseif (-not $literalArguments -and $value.StartsWith('-')) {
                return
            } else {
                $keywords.Add($value)
            }
        }
        if ($wordToComplete.Length -gt 0 -and -not $currentFound) { return }
        if (-not $literalArguments -and $currentWord.StartsWith('-')) { return }
        if ($currentWord.Length -gt 0) { $keywords.Add($currentWord) }
        $completionArguments = @('--complete')
        if ($commandName -eq 'jc' -or $commandName -eq 'jco') { $completionArguments += '--child' }
        $completionArguments += '--'
        $completionArguments += $keywords.ToArray()
        $paths = @(Invoke-AutojumpWindowsBackend -Arguments $completionArguments 2>$null)
        if ($LASTEXITCODE -ne 0) { return }
        foreach ($path in $paths) {
            $path = [string]$path
            if ([string]::IsNullOrWhiteSpace($path) -or $path -eq '.') { continue }
            $quotedPath = "'" + $path.Replace("'", "''") + "'"
            [System.Management.Automation.CompletionResult]::new(
                $quotedPath, $path,
                [System.Management.Automation.CompletionResultType]::ProviderContainer, $path
            )
        }
    } catch {
    } finally {
        $global:LASTEXITCODE = $savedExitCode
    }
}

function global:Update-AutojumpWindowsLocation {
    param([string]$Directory)

    Invoke-AutojumpWindowsBackend -Arguments @('--add', $Directory) >$null 2>$null
    if ($LASTEXITCODE -ne 0) { throw 'Could not record directory.' }
}

if ($null -eq $ExecutionContext.SessionState.PSVariable.Get('AutojumpWindowsPromptWrapper')) {
    $global:AutojumpWindowsOriginalPrompt = $function:prompt
    if ($null -eq $global:AutojumpWindowsOriginalPrompt) {
        $global:AutojumpWindowsOriginalPrompt = { 'PS> ' }
    }
    function global:prompt {
        param($AutojumpWindowsSavedExitCode = $global:LASTEXITCODE)

        try {
            & $global:AutojumpWindowsOriginalPrompt
            try {
                $ErrorActionPreference = 'Stop'
                $PSNativeCommandUseErrorActionPreference = $false
                $location = $ExecutionContext.SessionState.Path.CurrentLocation
                if ($location.Provider.Name -eq 'FileSystem') {
                    Update-AutojumpWindowsLocation -Directory $location.ProviderPath
                }
            } catch {
            }
        } finally {
            $global:LASTEXITCODE = $AutojumpWindowsSavedExitCode
        }
    }
    $global:AutojumpWindowsPromptWrapper = $function:prompt
}
