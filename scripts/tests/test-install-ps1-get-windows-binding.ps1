# Windows-only test for install.ps1's get-windows native binding repair helper.
#
# Run from PowerShell:
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/tests/test-install-ps1-get-windows-binding.ps1

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path))
$installScript = Join-Path $repoRoot 'scripts\install.ps1'

if (-not (Test-Path $installScript)) {
    throw "Could not locate install.ps1 at $installScript"
}

$testRoot = Join-Path $env:TEMP "hermes-install-get-windows-binding-test-$([guid]::NewGuid())"
New-Item -ItemType Directory -Path $testRoot | Out-Null

function Assert-True {
    param([bool]$Condition, [string]$Label)
    if (-not $Condition) {
        throw "FAIL: $Label"
    }
    Write-Host "OK: $Label"
}

try {
    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile(
        $installScript, [ref]$tokens, [ref]$parseErrors
    )
    if ($parseErrors.Count -gt 0) {
        throw "install.ps1 has parse errors: $($parseErrors -join '; ')"
    }

    $fnAst = $ast.FindAll(
        {
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
                $node.Name -eq 'Repair-WindowsGetWindowsBinding'
        }, $true
    ) | Select-Object -First 1

    if (-not $fnAst) {
        throw 'Repair-WindowsGetWindowsBinding not found in install.ps1'
    }

    function Write-Info { param($Message) Write-Host $Message }
    function Write-Warn { param($Message) Write-Warning $Message }
    function Write-Success { param($Message) Write-Host $Message }

    . ([scriptblock]::Create($fnAst.Extent.Text))

    $fn = Get-Command Repair-WindowsGetWindowsBinding -ErrorAction SilentlyContinue
    Assert-True ($null -ne $fn) 'Repair-WindowsGetWindowsBinding function is defined'

    $installDir = Join-Path $testRoot 'install'
    $bindingDir = Join-Path $installDir 'node_modules\get-windows\lib\binding\test-win32-x64'
    New-Item -ItemType Directory -Path $bindingDir -Force | Out-Null

    $npmLog = Join-Path $testRoot 'npm-invocation.log'
    $npmCmd = Join-Path $testRoot 'npm.cmd'
    $cmdText = "@echo off`r`necho %* >> $npmLog`r`nexit /b 0"
    Set-Content -Path $npmCmd -Value $cmdText -Encoding Ascii

    $result = Repair-WindowsGetWindowsBinding -InstallDir $installDir -npmExe $npmCmd
    Assert-True ($result) 'Repair-WindowsGetWindowsBinding returns true when binding is missing'

    $invocation = Get-Content -Path $npmLog -Raw
    Assert-True ($invocation -match 'rebuild get-windows --workspace apps/desktop') 'npm rebuild is invoked for missing binding'

    Remove-Item -LiteralPath $npmLog -Force -ErrorAction SilentlyContinue

    New-Item -ItemType File -Path (Join-Path $bindingDir 'node-get-windows.node') | Out-Null
    $result2 = Repair-WindowsGetWindowsBinding -InstallDir $installDir -npmExe $npmCmd
    Assert-True ($result2) 'Repair-WindowsGetWindowsBinding returns true when binding is already present'
    Assert-True (-not (Test-Path $npmLog)) 'npm is not invoked when valid binding exists'

    Write-Host 'All get-windows binding repair helper tests passed.'
    exit 0
} finally {
    if (Test-Path $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
