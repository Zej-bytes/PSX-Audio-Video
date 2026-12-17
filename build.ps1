param(
    [switch]$Prove,
    [switch]$Audit,
    [switch]$Probe
)

$ErrorActionPreference = "Stop"
$AlireBin = "C:\Program Files\Alire\bin"
$ExtraPaths = @("C:\GNAT\2021\bin", "C:\GNAT\2021\libexec\spark\bin")
if (Test-Path $AlireBin) {
    $ExtraPaths += $AlireBin
}
$env:PATH = ($ExtraPaths -join ";") + ";$env:PATH"

$AlrExe = Join-Path $AlireBin "alr.exe"

function Invoke-Checked {
    param([string]$Exe, [string[]]$Arguments)
    & $Exe @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "Command failed with exit code ${LASTEXITCODE}: $Exe $($Arguments -join ' ')"
    }
}

function Invoke-ToolchainTool {
    param([string]$Tool, [string[]]$Arguments)
    if (Get-Command $Tool -ErrorAction SilentlyContinue) {
        Invoke-Checked $Tool $Arguments
    } elseif (Test-Path $AlrExe) {
        Invoke-Checked $AlrExe (@("-n", "exec", "--", $Tool) + $Arguments)
    } else {
        throw "Tool '$Tool' not found on PATH and Alire ($AlrExe) is unavailable"
    }
}

$HelperScriptsDir = $env:SPARK_HELPER_SCRIPTS_DIR
$PrecheckScript  = if ($HelperScriptsDir) { Join-Path $HelperScriptsDir "spark_precheck.py" } else { "" }
$BoundaryScript  = if ($HelperScriptsDir) { Join-Path $HelperScriptsDir "spark_boundary_audit.py" } else { "" }
$ProverScript    = if ($HelperScriptsDir) { Join-Path $HelperScriptsDir "spark_prove_utilizer.py" } else { "" }
$PythonExe = ""
$PyCmd = Get-Command python -ErrorAction SilentlyContinue
if ($PyCmd) { $PythonExe = $PyCmd.Source }

if ($PrecheckScript -and $PythonExe -and (Test-Path $PrecheckScript)) {
    Write-Host "Running SPARK precheck on src/core..."
    Invoke-Checked $PythonExe @($PrecheckScript, "src/core", "--strict-imports")
}

if ($BoundaryScript -and $PythonExe -and (Test-Path $BoundaryScript)) {
    Write-Host "Running SPARK TCB/boundary audit on src/core..."
    Invoke-Checked $PythonExe @($BoundaryScript, "src/core", "--fail-on-warnings")
}

New-Item -ItemType Directory -Force -Path obj\gui | Out-Null
Write-Host "Compiling Win32 GUI resources (assets/extracting.gif, assets/Ada_PSX.jpg)..."
Invoke-ToolchainTool "windres" @("-i", "src/gui/resources.rc", "-O", "coff", "-o", "obj/gui/resources.o")

$BuildExtraArgs = @()
if ($Audit) {
    $BuildExtraArgs = @("-f", "-cargs", "-fstack-usage")
}

Write-Host "Verifying SPARK core compile-time restrictions (gnat_core.adc)..."
Invoke-ToolchainTool "gprbuild" @("-f", "-p", "-P", "psx_core.gpr", "-XPSX_CORE_RESTRICT=on")

Write-Host "Building CLI, GUI, and AUnit test suite..."
Invoke-ToolchainTool "gprbuild" (@("-f", "-p", "-P", "psx_core.gpr") + $BuildExtraArgs)
Invoke-ToolchainTool "gprbuild" (@("-p", "-P", "psx_cli.gpr") + $BuildExtraArgs)
Invoke-ToolchainTool "gprbuild" (@("-p", "-P", "psx_gui.gpr") + $BuildExtraArgs)
Invoke-ToolchainTool "gprbuild" (@("-p", "-P", "psx_tests.gpr") + $BuildExtraArgs)

Write-Host "Running AUnit tests..."
Invoke-Checked ".\bin\test_suite.exe" @()

if ($Audit) {
    if ($BoundaryScript -and $PythonExe -and (Test-Path $BoundaryScript)) {
        Write-Host "Running full SPARK/FFI boundary inventory on src..."
        Invoke-Checked $PythonExe @($BoundaryScript, "src", "--fail-on-warnings")
    }
    Write-Host "Top 15 worst static stack frames (-fstack-usage):"
    $SuFiles = Get-ChildItem -Path obj -Recurse -Filter *.su -ErrorAction SilentlyContinue
    if ($SuFiles) {
        $SuFiles | ForEach-Object { Get-Content $_.FullName } |
            ForEach-Object {
                $parts = $_ -split "`t"
                if ($parts.Length -ge 3) {
                    [PSCustomObject]@{
                        Bytes = [int]$parts[1]
                        Kind  = $parts[2]
                        Frame = $parts[0]
                    }
                }
            } | Sort-Object Bytes -Descending | Select-Object -First 15 | Format-Table -AutoSize
    }
}

if ($Probe) {
    $ProbeScript = Join-Path $PSScriptRoot "scripts\live_gui_probe.ps1"
    if (-not (Test-Path $ProbeScript)) {
        throw "Live GUI/audio probe script not found at $ProbeScript"
    }
    Write-Host "Running live GUI & WinMM audio verification probe..."
    Invoke-Checked "powershell" @("-ExecutionPolicy", "Bypass", "-File", $ProbeScript)
}

if ($Prove) {
    if (-not (Test-Path $AlrExe)) {
        throw "Alire (alr.exe) not found at $AlrExe"
    }
    if ($ProverScript -and $PythonExe -and (Test-Path $ProverScript)) {
        Write-Host "Running GNATprove Silver proof via spark_prove_utilizer.py..."
        Invoke-Checked $PythonExe @($ProverScript, "-P", "psx_core.gpr", "--mode=all", "--level=2", "--max-vcs=5", "--max-attempts=2", "--reset-state", "--", "--counterexamples=on", "--warnings=error", "--checks-as-errors=on", "-j0", "--report=statistics")
    } else {
        Write-Host "Running GNATprove Silver proof on psx_core.gpr via Alire..."
        Invoke-Checked $AlrExe @("-n", "exec", "--", "gnatprove", "-P", "psx_core.gpr", "--mode=all", "--level=2", "--counterexamples=on", "--warnings=error", "--checks-as-errors=on", "-j0", "--report=statistics")
    }
}
