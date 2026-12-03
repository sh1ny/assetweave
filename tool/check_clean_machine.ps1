<#
.SYNOPSIS
Runs existing AssetWeave builds without either SDK.
.DESCRIPTION
This checks process launch, console help, and exit status. It does not check
app-local VC++ runtime files or DLL imports.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $AppExecutable,
    [Parameter(Mandatory)] [string] $McpExecutable,
    [switch] $ConsoleOnly
)

$ErrorActionPreference = 'Stop'

function Get-ExecutablePath([string] $Path, [string] $Label) {
    $file = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
    if ($file -isnot [IO.FileInfo] -or $file.Extension -ine '.exe') {
        throw "$Label executable not found: $Path"
    }
    return $file.FullName
}

$app = Get-ExecutablePath $AppExecutable 'App'
$mcp = Get-ExecutablePath $McpExecutable 'MCP'
$work = Join-Path ([IO.Path]::GetTempPath()) ('AssetWeave-' + [Guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $work
try {
    $stdout = Join-Path $work 'help.txt'
    $stderr = Join-Path $work 'error.txt'
    $console = Start-Process -FilePath $mcp -ArgumentList '--help' -WorkingDirectory $work `
        -RedirectStandardOutput $stdout -RedirectStandardError $stderr -NoNewWindow -Wait -PassThru
    if ($console.ExitCode -ne 0) {
        $details = Get-Content -LiteralPath $stderr -Raw
        throw "$(Split-Path -Leaf $mcp) --help exited with code $($console.ExitCode): $details"
    }
    $usage = Get-Content -LiteralPath $stdout -Raw
    if ($usage -cnotmatch '^Usage: assetweave-mcp(\s|$)') {
        throw "$(Split-Path -Leaf $mcp) --help did not print AssetWeave usage"
    }
    Write-Output $usage.TrimEnd()

    if (-not $ConsoleOnly) {
        Write-Host 'Check that the AssetWeave window appears, then close it.'
        $desktop = Start-Process -FilePath $app -WorkingDirectory $work -Wait -PassThru
        if ($desktop.ExitCode -ne 0) {
            throw "$(Split-Path -Leaf $app) exited with code $($desktop.ExitCode)"
        }
    }
} finally {
    Remove-Item -LiteralPath $work -Recurse -Force
}
