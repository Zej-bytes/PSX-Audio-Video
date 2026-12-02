$ErrorActionPreference = "Stop"
$env:PATH = "C:\GNAT\2021\bin;$env:PATH"

function Invoke-Checked {
    param([string]$Exe, [string[]]$Arguments)
    & $Exe @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "Command failed with exit code ${LASTEXITCODE}: $Exe $($Arguments -join ' ')"
    }
}

New-Item -ItemType Directory -Force -Path obj\gui | Out-Null
Write-Host "Compiling Win32 GUI resource (assets/extracting.gif)..."
Invoke-Checked "windres" @("-i", "src/gui/resources.rc", "-O", "coff", "-o", "obj/gui/resources.o")

Write-Host "Building CLI, GUI, and AUnit test suite..."
Invoke-Checked "gprbuild" @("-p", "-P", "psx_cli.gpr")
Invoke-Checked "gprbuild" @("-p", "-P", "psx_gui.gpr")
Invoke-Checked "gprbuild" @("-p", "-P", "psx_tests.gpr")

Write-Host "Running AUnit tests..."
Invoke-Checked ".\bin\test_suite.exe" @()
