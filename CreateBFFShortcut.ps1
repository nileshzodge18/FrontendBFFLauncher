Add-Type -AssemblyName System.Drawing

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$icoPath = Join-Path $scriptDir "BFF.ico"
$shortcutPath = Join-Path $scriptDir "BFF Frontend Launcher.lnk"

# Generate BFF icon matching Service Manager style
$sizes = @(256, 48, 32, 16)
$bitmaps = @()

foreach ($sz in $sizes) {
    [int]$s = $sz
    $bmp = New-Object System.Drawing.Bitmap($s, $s)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::ClearTypeGridFit
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic

    # Dark background (matches app header: 24,24,32)
    $darkBg = [System.Drawing.Color]::FromArgb(24, 24, 32)
    $indigo = [System.Drawing.Color]::FromArgb(99, 102, 241)

    # Rounded rectangle background
    $radius = [int]($s * 0.22)
    $rect = New-Object System.Drawing.Rectangle(0, 0, ($s - 1), ($s - 1))
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $path.AddArc($rect.X, $rect.Y, $radius, $radius, 180, 90)
    $path.AddArc($rect.Right - $radius, $rect.Y, $radius, $radius, 270, 90)
    $path.AddArc($rect.Right - $radius, $rect.Bottom - $radius, $radius, $radius, 0, 90)
    $path.AddArc($rect.X, $rect.Bottom - $radius, $radius, $radius, 90, 90)
    $path.CloseFigure()
    $bgBrush = New-Object System.Drawing.SolidBrush($darkBg)
    $g.FillPath($bgBrush, $path)

    # "BFF" text in indigo (like the app header)
    $fontSize = [float]($s * 0.28)
    $font = New-Object System.Drawing.Font("Segoe UI Black", $fontSize, [System.Drawing.FontStyle]::Bold)
    $textBrush = New-Object System.Drawing.SolidBrush($indigo)
    $sf = New-Object System.Drawing.StringFormat
    $sf.Alignment = [System.Drawing.StringAlignment]::Center
    $sf.LineAlignment = [System.Drawing.StringAlignment]::Center
    $sf.FormatFlags = [System.Drawing.StringFormatFlags]::NoWrap
    $textRect = New-Object System.Drawing.RectangleF(0, 0, $s, $s)
    $g.DrawString("BFF", $font, $textBrush, $textRect, $sf)

    $g.Dispose()
    $font.Dispose()
    $bitmaps += $bmp
}

# Write .ico file (multi-size)
$ms = New-Object System.IO.MemoryStream
$bw = New-Object System.IO.BinaryWriter($ms)

$count = $bitmaps.Count
# ICO header
$bw.Write([uint16]0)      # reserved
$bw.Write([uint16]1)      # type = icon
$bw.Write([uint16]$count) # count

# Collect PNG data for each size
$pngDataList = @()
foreach ($bmp in $bitmaps) {
    $pngMs = New-Object System.IO.MemoryStream
    $bmp.Save($pngMs, [System.Drawing.Imaging.ImageFormat]::Png)
    $pngDataList += ,($pngMs.ToArray())
    $pngMs.Dispose()
}

# Calculate offset (header=6, each entry=16)
$dataOffset = 6 + ($count * 16)

# Write directory entries
for ($i = 0; $i -lt $count; $i++) {
    [int]$s = $sizes[$i]
    $w = if ($s -ge 256) { 0 } else { $s }
    $h = if ($s -ge 256) { 0 } else { $s }
    $bw.Write([byte]$w)           # width
    $bw.Write([byte]$h)           # height
    $bw.Write([byte]0)            # color palette
    $bw.Write([byte]0)            # reserved
    $bw.Write([uint16]1)          # color planes
    $bw.Write([uint16]32)         # bits per pixel
    $bw.Write([uint32]$pngDataList[$i].Length)  # size
    $bw.Write([uint32]$dataOffset)              # offset
    $dataOffset += $pngDataList[$i].Length
}

# Write PNG data
foreach ($pngData in $pngDataList) {
    $bw.Write($pngData)
}

$bw.Flush()
[System.IO.File]::WriteAllBytes($icoPath, $ms.ToArray())
$bw.Dispose()
$ms.Dispose()

foreach ($bmp in $bitmaps) { $bmp.Dispose() }

Write-Host "Icon created: $icoPath"

# Create shortcut pointing to powershell.exe (required for taskbar pinning)
$ps1Path = Join-Path $scriptDir "StartBFFandUI.ps1"
$ws = New-Object -ComObject WScript.Shell
$sc = $ws.CreateShortcut($shortcutPath)
$sc.TargetPath = "powershell.exe"
$sc.Arguments = "-ExecutionPolicy Bypass -WindowStyle Hidden -File `"$ps1Path`""
$sc.WorkingDirectory = $scriptDir
$sc.IconLocation = "$icoPath,0"
$sc.WindowStyle = 7  # minimized
$sc.Save()

Write-Host "Shortcut created: $shortcutPath"
Write-Host ""
Write-Host "You can now use 'BFF Frontend Launcher.lnk' with the BFF icon!"
Write-Host "Pin it to taskbar or copy to Desktop."
pause

