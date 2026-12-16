param(
    [Parameter(Mandatory=$true)][string]$ImagePath,
    [Parameter(Mandatory=$true)][string]$OutputPath
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Runtime.WindowsRuntime
Add-Type -AssemblyName System.Drawing
$null = [Windows.Storage.StorageFile, Windows.Storage, ContentType=WindowsRuntime]
$null = [Windows.Storage.FileAccessMode, Windows.Storage, ContentType=WindowsRuntime]
$null = [Windows.Storage.Streams.IRandomAccessStream, Windows.Storage.Streams, ContentType=WindowsRuntime]
$null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics.Imaging, ContentType=WindowsRuntime]
$null = [Windows.Graphics.Imaging.SoftwareBitmap, Windows.Graphics.Imaging, ContentType=WindowsRuntime]
$null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType=WindowsRuntime]
$null = [Windows.Media.Ocr.OcrResult, Windows.Foundation, ContentType=WindowsRuntime]
$null = [Windows.Globalization.Language, Windows.Globalization, ContentType=WindowsRuntime]

$script:asTaskMethod = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.IsGenericMethod -and $_.GetParameters().Count -eq 1 -and
    $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
} | Select-Object -First 1
function Wait-WinRt($Operation, [Type]$ResultType) {
    $task = $script:asTaskMethod.MakeGenericMethod($ResultType).Invoke($null, @($Operation))
    if (!$task.Wait(10000)) { throw 'Reading the selected number timed out.' }
    return $task.Result
}

Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition ([System.IO.File]::ReadAllText((Join-Path $PSScriptRoot 'NumberPixels.cs')))

$variantPath = $OutputPath + '.variant.png'
try {
    $source = [System.Drawing.Bitmap]::new($ImagePath)
    try {
        if ($source.Width -gt 2000 -or $source.Height -gt 1000) { throw 'Select a smaller area around one number.' }
        $analysis = [NumberImage]::Analyse($source)
        if ($analysis.Status -eq 'multiple') { throw 'More than one quantity is selected. Select just one number.' }
        if ($analysis.Status -eq 'unclear') { throw 'Some digits are unclear. Include the whole number and try again.' }
        $pixelReading = $analysis.Text
        if (!$pixelReading) {
            $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage([Windows.Globalization.Language]::new('en-US'))
            if (!$engine) { $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages() }
            if (!$engine) { throw 'No Windows OCR language is installed. Add English in Windows language settings.' }
        }
        $readings = [System.Collections.Generic.List[string]]::new()
        if ($pixelReading) { $readings.Add($pixelReading) }
        foreach ($isolate in $(if ($pixelReading) { @() } else { @($true, $false) })) {
            $prepared = [NumberImage]::Prepare($source, $isolate)
            try { $prepared.Save($variantPath, [System.Drawing.Imaging.ImageFormat]::Png) }
            finally { $prepared.Dispose() }
            $imageFile = Wait-WinRt ([Windows.Storage.StorageFile]::GetFileFromPathAsync($variantPath)) ([Windows.Storage.StorageFile])
            $stream = Wait-WinRt ($imageFile.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
            try {
                $decoder = Wait-WinRt ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
                $softwareBitmap = Wait-WinRt ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
                try { $result = Wait-WinRt ($engine.RecognizeAsync($softwareBitmap)) ([Windows.Media.Ocr.OcrResult]) }
                finally { $softwareBitmap.Dispose() }
                foreach ($line in $result.Lines) {
                    $reading = $line.Text.Trim()
                    if ($reading -and !$readings.Contains($reading)) { $readings.Add($reading) }
                }
            } finally { $stream.Dispose() }
        }
        $output = "OK`n" + ($readings -join "`n")
    } finally { $source.Dispose() }
} catch {
    $output = "ERROR`n" + $_.Exception.Message
} finally {
    if (Test-Path -LiteralPath $variantPath) { Remove-Item -LiteralPath $variantPath }
}
[System.IO.File]::WriteAllText($OutputPath + '.tmp', $output, [System.Text.UTF8Encoding]::new($false))
Move-Item -LiteralPath ($OutputPath + '.tmp') -Destination $OutputPath -Force
