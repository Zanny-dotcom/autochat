param(
    [switch]$NativeInputTest,
    [string]$AutoHotkeyRoot = 'C:\Program Files\AutoHotkey'
)

$ErrorActionPreference = 'Stop'
$workspace = $PSScriptRoot
$interpreter = Join-Path $AutoHotkeyRoot 'v2\AutoHotkey64.exe'
$compiler = Join-Path $AutoHotkeyRoot 'Compiler\Ahk2Exe.exe'
if (!(Test-Path -LiteralPath $interpreter) -or !(Test-Path -LiteralPath $compiler)) {
    throw 'Install AutoHotkey v2 and its Ahk2Exe compiler, or specify -AutoHotkeyRoot.'
}
$artifacts = Join-Path $workspace 'tests\artifacts'
$assets = Join-Path $workspace 'assets'
$distribution = Join-Path $workspace 'dist'
New-Item -ItemType Directory -Force -Path $artifacts, $assets, $distribution | Out-Null

function Invoke-CheckedProcess {
    param([string]$Program, [string[]]$Arguments, [string]$Name)
    $stdout = Join-Path $artifacts ($Name + '.out.log')
    $stderr = Join-Path $artifacts ($Name + '.err.log')
    # Every argument originates here, with paths quoted for Windows CreateProcess.
    $quoted = @($Arguments | ForEach-Object { '"' + $_.Replace('"', '\"') + '"' })
    $process = Start-Process -FilePath $Program -ArgumentList $quoted -WorkingDirectory $workspace `
        -WindowStyle Hidden -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    # Keep a process handle so Windows PowerShell retains the exit code after exit.
    $processHandle = $process.Handle
    if (!$process.WaitForExit(60000)) {
        $process.Kill()
        throw "$Name timed out. See $artifacts."
    }
    $process.WaitForExit()
    $output = Get-Content -LiteralPath $stdout -Raw
    $errors = Get-Content -LiteralPath $stderr -Raw
    if ($output) { Write-Output $output.Trim() }
    if ($errors) { Write-Output $errors.Trim() }
    if ($process.ExitCode -ne 0) { throw "$Name failed with exit code $($process.ExitCode)." }
}

Invoke-CheckedProcess $interpreter @('/ErrorStdOut', (Join-Path $workspace 'tests\CoreTests.ahk')) 'core-tests'
Invoke-CheckedProcess $interpreter @('/ErrorStdOut', (Join-Path $workspace 'tests\PlaybackTiming.ahk')) 'playback-timing-tests'
Invoke-CheckedProcess $interpreter @('/ErrorStdOut', (Join-Path $workspace 'tests\UiSmoke.ahk'), '--test') 'ui-tests'
Invoke-CheckedProcess $interpreter @('/ErrorStdOut', (Join-Path $workspace 'tests\AppFlow.ahk'), '--test') 'app-flow-tests'
Invoke-CheckedProcess $interpreter @('/ErrorStdOut', (Join-Path $workspace 'tests\RecordingFocus.ahk'), '--test') 'recording-focus-tests'
Invoke-CheckedProcess $interpreter @('/ErrorStdOut', (Join-Path $workspace 'tests\Calculator.ahk'), '--test') 'calculator-tests'
if ($NativeInputTest) {
    Invoke-CheckedProcess $interpreter @('/ErrorStdOut', (Join-Path $workspace 'tests\NativeInput.ahk')) 'native-tests'
    Invoke-CheckedProcess $interpreter @('/ErrorStdOut', (Join-Path $workspace 'tests\NativeCapture.ahk'), '--test') 'native-capture-tests'
}

Add-Type -AssemblyName System.Drawing
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class DiamondIconNative {
    [DllImport("user32.dll")] public static extern bool DestroyIcon(IntPtr handle);
}
'@
$iconPath = Join-Path $assets 'diamond.ico'
$bitmap = New-Object System.Drawing.Bitmap 64, 64
$graphics = [System.Drawing.Graphics]::FromImage($bitmap)
$graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
$graphics.Clear([System.Drawing.Color]::Transparent)
$outline = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 7, 67, 45))
$green = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 54, 255, 152))
$light = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 189, 255, 220))
$graphics.FillPolygon($outline, [System.Drawing.Point[]]@([System.Drawing.Point]::new(32,2), [System.Drawing.Point]::new(59,32), [System.Drawing.Point]::new(32,62), [System.Drawing.Point]::new(5,32)))
$graphics.FillPolygon($green, [System.Drawing.Point[]]@([System.Drawing.Point]::new(32,8), [System.Drawing.Point]::new(53,32), [System.Drawing.Point]::new(32,56), [System.Drawing.Point]::new(11,32)))
$graphics.FillPolygon($light, [System.Drawing.Point[]]@([System.Drawing.Point]::new(32,8), [System.Drawing.Point]::new(32,32), [System.Drawing.Point]::new(11,32)))
$handle = $bitmap.GetHicon()
$icon = [System.Drawing.Icon]::FromHandle($handle)
$stream = [System.IO.File]::Create($iconPath)
try { $icon.Save($stream) } finally {
    $stream.Dispose()
    $icon.Dispose()
    [DiamondIconNative]::DestroyIcon($handle) | Out-Null
    $outline.Dispose(); $green.Dispose(); $light.Dispose()
    $graphics.Dispose(); $bitmap.Dispose()
}

$executable = Join-Path $distribution 'DiamondReplay.exe'
Invoke-CheckedProcess $compiler @('/in', (Join-Path $workspace 'DiamondReplay.ahk'), '/out', $executable,
    '/base', $interpreter, '/icon', $iconPath, '/silent', 'verbose') 'compile'
if (!(Test-Path -LiteralPath $executable)) { throw 'The compiler did not create an executable.' }
Invoke-CheckedProcess $executable @('--check') 'packaged-check'
Invoke-CheckedProcess $interpreter @('/ErrorStdOut', (Join-Path $workspace 'tests\PackagedSmoke.ahk'), $executable) 'packaged-ui'
Copy-Item -LiteralPath (Join-Path $workspace 'README.md') -Destination (Join-Path $distribution 'README.md') -Force
Copy-Item -LiteralPath (Join-Path $AutoHotkeyRoot 'license.txt') -Destination (Join-Path $distribution 'AutoHotkey-LICENSE.txt') -Force
Write-Output "Built $executable"
