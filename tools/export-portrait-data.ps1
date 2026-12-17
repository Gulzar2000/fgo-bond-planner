param([int]$Size = 64, [long]$Quality = 85)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$project = Split-Path -Parent $PSScriptRoot
$portraitsDir = Join-Path $project 'portraits'
$outputPath = Join-Path $project 'portrait-data.js'

$encoder = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() |
    Where-Object { $_.MimeType -eq 'image/jpeg' } |
    Select-Object -First 1
$encoderParams = New-Object System.Drawing.Imaging.EncoderParameters(1)
$encoderParams.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter(
    [System.Drawing.Imaging.Encoder]::Quality, $Quality
)

$files = Get-ChildItem -LiteralPath $portraitsDir -File -Filter '*.png' |
    Where-Object { $_.BaseName -match '^(svt|ce)-[0-9]+$' } |
    Sort-Object Name

$entries = [System.Collections.Generic.List[string]]::new($files.Count)
foreach ($file in $files) {
    $src = [System.Drawing.Bitmap]::FromFile($file.FullName)
    $dst = New-Object System.Drawing.Bitmap($Size, $Size)
    $graphics = [System.Drawing.Graphics]::FromImage($dst)
    $ms = New-Object System.IO.MemoryStream
    try {
        $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
        $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $graphics.DrawImage($src, 0, 0, $Size, $Size)
        $dst.Save($ms, $encoder, $encoderParams)
        $b64 = [Convert]::ToBase64String($ms.ToArray())
        $entries.Add("`"$($file.BaseName)`":`"$b64`"")
    } finally {
        $ms.Dispose()
        $graphics.Dispose()
        $dst.Dispose()
        $src.Dispose()
    }
}

$content = "/* SPDX-License-Identifier: AGPL-3.0-or-later */`n" +
    "globalThis.BOND_PORTRAIT_DATA={" + ($entries -join ',') + "};`n"
[System.IO.File]::WriteAllText($outputPath, $content, [System.Text.UTF8Encoding]::new($false))
Write-Output ("Wrote $($files.Count) portraits to $outputPath ($([math]::Round((Get-Item -LiteralPath $outputPath).Length / 1KB, 1)) KB)")
