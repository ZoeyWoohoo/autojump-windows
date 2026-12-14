param([string]$Destination = "$PSScriptRoot\..\dist")

$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath("$PSScriptRoot\..")
Push-Location -LiteralPath $root
try {
    cargo build --locked --release
    if ($LASTEXITCODE -ne 0) { throw 'Rust build failed.' }
    $destinationPath = [IO.Path]::GetFullPath($Destination)
    [IO.Directory]::CreateDirectory($destinationPath) | Out-Null
    [IO.File]::Copy("$root\target\release\autojump-windows.exe", "$destinationPath\autojump-windows.exe", $true)
    [IO.File]::Copy("$root\powershell\autojump-windows-init.ps1", "$destinationPath\autojump-windows-init.ps1", $true)
    [IO.File]::Copy("$root\scripts\install.ps1", "$destinationPath\install.ps1", $true)
    [IO.File]::Copy("$root\LICENSE", "$destinationPath\LICENSE", $true)
    [IO.File]::Copy("$root\NOTICE", "$destinationPath\NOTICE", $true)
    [IO.File]::Copy("$root\README.md", "$destinationPath\README.md", $true)
    [IO.File]::Copy("$root\README.zh-CN.md", "$destinationPath\README.zh-CN.md", $true)
    [IO.File]::Delete("$destinationPath\autojump-windows.ps1")
    Write-Output $destinationPath
} finally {
    Pop-Location
}
