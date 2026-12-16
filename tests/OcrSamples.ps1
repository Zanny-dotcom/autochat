param(
    [Parameter(Mandatory=$true)][string]$SampleImage,
    [switch]$DetailedExample
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$workspace = Split-Path $PSScriptRoot -Parent
$artifactDirectory = Join-Path $PSScriptRoot 'artifacts'
New-Item -ItemType Directory -Force -Path $artifactDirectory | Out-Null
# Optional regression against either supplied example. The image
# remains local and is not included in the repository or portable application.
$samples = @(
    @(18,28,62,27,'432K'), @(101,28,70,27,'24234'), @(183,28,58,27,'3434'),
    @(265,28,72,27,'10000'), @(18,101,70,27,'2147M'), @(101,101,65,27,'20M')
)
if ($DetailedExample) {
    $samples = @(
        @(37,47,24,26,'2'), @(131,47,25,26,'2'), @(225,47,25,26,'2'), @(320,47,25,26,'2'),
        @(414,47,40,26,'25'), @(507,47,67,26,'10012'), @(599,47,65,26,'432K'),
        @(693,47,77,26,'24234'), @(37,118,60,27,'3434'), @(132,118,70,27,'2147M'), @(225,118,58,27,'20M')
    )
}
$sourceImage = [System.Drawing.Bitmap]::new((Resolve-Path -LiteralPath $SampleImage).Path)
try {
    for ($index=0; $index -lt $samples.Count; $index++) {
        $sample = $samples[$index]
        $cropPath = Join-Path $artifactDirectory ('ocr-example-' + $index + '.png')
        $outputPath = Join-Path $artifactDirectory ('ocr-example-' + $index + '.txt')
        $crop = $sourceImage.Clone([System.Drawing.Rectangle]::new($sample[0],$sample[1],$sample[2],$sample[3]),$sourceImage.PixelFormat)
        try { $crop.Save($cropPath,[System.Drawing.Imaging.ImageFormat]::Png) }
        finally { $crop.Dispose() }
        & (Join-Path $workspace 'lib\NumberOcr.ps1') -ImagePath $cropPath -OutputPath $outputPath
        $actual = ([System.IO.File]::ReadAllText($outputPath)).Trim()
        if ($actual -ne ("OK`n" + $sample[4])) { throw "OCR sample $index failed: $actual" }
    }
    if ($DetailedExample) {
        $wideSamples = @(
            @(37,43,60,78,'2'), @(414,43,80,78,'25'), @(507,43,80,78,'10012'), @(599,43,80,78,'432K'),
            @(693,43,80,78,'24234'), @(37,114,80,83,'3434'), @(132,114,80,83,'2147M'), @(225,114,80,83,'20M')
        )
        foreach ($sample in $wideSamples) {
            $crop = $sourceImage.Clone([System.Drawing.Rectangle]::new($sample[0],$sample[1],$sample[2],$sample[3]),$sourceImage.PixelFormat)
            try {
                $reading = [NumberImage]::Analyse($crop)
                if ($reading.Status -ne 'found' -or $reading.Text -ne $sample[4]) {
                    throw ('Wider crop failed: expected ' + $sample[4] + ', got ' + $reading.Status + ' ' + $reading.Text)
                }
            } finally { $crop.Dispose() }
        }
        # A crop of the entire example must never silently choose one quantity.
        if ([NumberImage]::Analyse($sourceImage).Status -ne 'multiple') {
            throw 'The reader must reject a selection with multiple quantities.'
        }
        # Adjacent groups are a long number only when their glyph spacing agrees.
        $longNumber = [System.Drawing.Bitmap]::new(109,26)
        $graphics = [System.Drawing.Graphics]::FromImage($longNumber)
        try {
            $graphics.Clear([System.Drawing.Color]::FromArgb(69,60,51))
            $graphics.DrawImage($sourceImage,[System.Drawing.Rectangle]::new(0,0,53,26),513,47,53,26,[System.Drawing.GraphicsUnit]::Pixel)
            $graphics.DrawImage($sourceImage,[System.Drawing.Rectangle]::new(56,0,53,26),513,47,53,26,[System.Drawing.GraphicsUnit]::Pixel)
            $reading = [NumberImage]::Analyse($longNumber)
            if ($reading.Text -ne '1001210012') { throw ('Shadowed long-number test failed: ' + $reading.Status + ' ' + $reading.Text) }
        } finally { $graphics.Dispose(); $longNumber.Dispose() }
    }
} finally { $sourceImage.Dispose() }
Write-Output ('PASS: ' + $samples.Count + ' supplied quantities and colour/suffix recognition.' + $(if ($DetailedExample) { ' Wider crops, a shadowed 10-digit number, and multi-number rejection also passed.' }))
