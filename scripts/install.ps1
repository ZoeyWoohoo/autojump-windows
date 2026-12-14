#requires -Version 5.1
param(
    [string]$Destination = "$env:LOCALAPPDATA\autojump-windows\bin",
    [string]$Source = $PSScriptRoot,
    [ValidateSet('User', 'Process')][string]$PathScope = 'User'
)

$ErrorActionPreference = 'Stop'
$sourcePath = [IO.Path]::GetFullPath($Source)
if ($sourcePath.Length -gt [IO.Path]::GetPathRoot($sourcePath).Length) { $sourcePath = $sourcePath.TrimEnd('\', '/') }
$destinationPath = [IO.Path]::GetFullPath($Destination)
if ($destinationPath.Length -gt [IO.Path]::GetPathRoot($destinationPath).Length) { $destinationPath = $destinationPath.TrimEnd('\', '/') }
if ($destinationPath.Contains(';')) { throw 'The installation directory cannot contain a semicolon because it must be added to PATH.' }
$files = @('autojump-windows.exe', 'autojump-windows-init.ps1', 'install.ps1', 'LICENSE', 'NOTICE', 'README.md', 'README.zh-CN.md')
foreach ($name in $files) {
    if (-not [IO.File]::Exists((Join-Path $sourcePath $name))) { throw "Missing distribution file: $name. Extract the complete release ZIP or build dist first." }
}
if ($sourcePath -ine $destinationPath) {
    [void][IO.Directory]::CreateDirectory($destinationPath)
    foreach ($name in $files) {
        [IO.File]::Copy((Join-Path $sourcePath $name), (Join-Path $destinationPath $name), $true)
    }
}
[IO.File]::Delete((Join-Path $destinationPath 'autojump-windows.ps1'))
$pathChanged = $false
$userPathChanged = $false
$targets = if ($PathScope -eq 'User') { @('User', 'Process') } else { @('Process') }
foreach ($target in $targets) {
    $environmentKey = $null
    try {
        if ($target -eq 'User') {
            $environmentKey = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Environment')
            $currentPath = $environmentKey.GetValue('Path', $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            $valueKind = if ($null -eq $currentPath) { [Microsoft.Win32.RegistryValueKind]::ExpandString } else { $environmentKey.GetValueKind('Path') }
        } else {
            $currentPath = [Environment]::GetEnvironmentVariable('Path', 'Process')
        }
        $containsDirectory = @($currentPath -split ';' | Where-Object {
            [Environment]::ExpandEnvironmentVariables($_).Trim().Trim('"').TrimEnd('\') -ieq $destinationPath.TrimEnd('\')
        }).Count -gt 0
        if (-not $containsDirectory) {
            $updatedPath = if ([string]::IsNullOrEmpty($currentPath)) { $destinationPath } else { $currentPath + ';' + $destinationPath }
            if ($target -eq 'User') {
                $environmentKey.SetValue('Path', $updatedPath, $valueKind)
                $userPathChanged = $true
            } else {
                [Environment]::SetEnvironmentVariable('Path', $updatedPath, 'Process')
            }
            $pathChanged = $true
        }
    } finally {
        if ($null -ne $environmentKey) { $environmentKey.Dispose() }
    }
}
if ($userPathChanged) {
    if (-not ('AutojumpWindows.EnvironmentNotification' -as [type])) {
        Add-Type -Namespace AutojumpWindows -Name EnvironmentNotification -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("user32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode)]
public static extern System.IntPtr SendMessageTimeout(System.IntPtr window, uint message, System.UIntPtr wParam, string lParam, uint flags, uint timeout, out System.UIntPtr result);
'@
    }
    $result = [UIntPtr]::Zero
    [void][AutojumpWindows.EnvironmentNotification]::SendMessageTimeout([IntPtr]0xffff, 0x1a, [UIntPtr]::Zero, 'Environment', 2, 1000, [ref]$result)
}
$profileLine = ". '" + (Join-Path $destinationPath 'autojump-windows-init.ps1').Replace("'", "''") + "'"
Write-Host 'Add this line to your PowerShell profile after any prompt/theme setup:'
Write-Host $profileLine
[pscustomobject]@{
    InstalledDirectory = $destinationPath
    PowerShellProfileLine = $profileLine
    PathChanged = $pathChanged
    ProfileChanged = $false
}
