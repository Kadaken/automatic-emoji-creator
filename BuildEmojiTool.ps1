param([switch]$PackageOnly)

$desk = [Environment]::GetFolderPath('Desktop')
$outDir = Join-Path ([Environment]::GetFolderPath('MyPictures')) 'Automatic Emoji Creator'
$tempPkg = Join-Path $env:TEMP "AutomaticEmojiCreator_Pkg"
if (Test-Path $tempPkg) { Remove-Item $tempPkg -Recurse -Force }
New-Item -ItemType Directory -Force -Path $tempPkg | Out-Null

$oldOutDir = Join-Path ([Environment]::GetFolderPath('MyPictures')) 'Teams Emojis'
$customPngCandidates = @(
    (Join-Path $outDir 'Microsoft Teams\pixel\pixel_chamelon.png'),
    (Join-Path $outDir 'Microsoft Teams\pixel\pixel_chameleon.png'),
    (Join-Path $oldOutDir 'pixel\pixel_chamelon.png'),
    (Join-Path $oldOutDir 'pixel\pixel_chameleon.png')
)
$foundCustomPng = $customPngCandidates | Where-Object { Test-Path $_ -PathType Leaf } | Select-Object -First 1
$b64IconPng = ""
if ($foundCustomPng) {
    $b64IconPng = [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($foundCustomPng))
}

$purePsScript = @'
param([Parameter(ValueFromRemainingArguments=$true)][string[]]$Files)

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

$outDir = Join-Path ([Environment]::GetFolderPath('MyPictures')) 'Automatic Emoji Creator'
if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Force -Path $outDir | Out-Null }

# Verified platform specifications:
# - Microsoft Teams: 128x128 PNG/JPG/GIF, < 256 KB recommended, 1-50 chars (a-z, 0-9, -, _)
# - Slack:           128x128 PNG/JPG/GIF, < 128 KB strict
# - Discord:         128x128 PNG/JPG/GIF/WEBP, < 256 KB strict, >= 2 chars (a-z, 0-9, _)
# - Google Chat:     128x128 PNG/JPG/GIF (64-500 px), < 256 KB strict
# - Twitch:          112x112 PNG (Auto-Resize 112-4096 px), <= 1 MB, transparent PNG required
# - YouTube:         48x48 PNG/JPG/GIF (48-480 px), < 1 MB, 3-10 alphanumeric chars
# - Telegram:        100x100 PNG/WEBP (strict 100x100), <= 512 KB
# - Custom:          128x128 PNG, no size cap (max quality)
$PlatformSpecs = [ordered]@{
    "Microsoft Teams" = @{ Size = 128; MinSize = 64;  MaxBytes = 262144;  AllowJpg = $true;  Naming = "teams";   Hint = "128x128 PNG, < 256 KB" }
    "Slack"           = @{ Size = 128; MinSize = 64;  MaxBytes = 131072;  AllowJpg = $true;  Naming = "default"; Hint = "128x128 PNG, < 128 KB" }
    "Discord"         = @{ Size = 128; MinSize = 64;  MaxBytes = 262144;  AllowJpg = $true;  Naming = "discord"; Hint = "128x128 PNG, < 256 KB, 2+ chars" }
    "Google Chat"     = @{ Size = 128; MinSize = 64;  MaxBytes = 262144;  AllowJpg = $true;  Naming = "default"; Hint = "128x128 PNG, < 256 KB" }
    "Twitch"          = @{ Size = 112; MinSize = 112; MaxBytes = 1048576; AllowJpg = $false; Naming = "default"; Hint = "112x112 transparent PNG, <= 1 MB" }
    "YouTube"         = @{ Size = 48;  MinSize = 48;  MaxBytes = 1048576; AllowJpg = $true;  Naming = "youtube"; Hint = "48x48 PNG, < 1 MB, 3-10 alnum" }
    "Telegram"        = @{ Size = 100; MinSize = 100; MaxBytes = 524288;  AllowJpg = $false; Naming = "default"; Hint = "100x100 PNG, <= 512 KB" }
    "Custom"          = @{ Size = 128; MinSize = 128; MaxBytes = 0;       AllowJpg = $false; Naming = "default"; Hint = "128x128 max-quality PNG" }
}

function Clean-Token {
    param([string]$Text, [string]$NamingMode = "default")
    if ([string]::IsNullOrWhiteSpace($Text)) { return "" }
    $tok = ((($Text -replace '[^a-zA-Z0-9_-]', '_') -replace '_+', '_').Trim('_')).ToLowerInvariant()
    switch ($NamingMode) {
        "discord" {
            $tok = ($tok -replace '-', '_').Trim('_')
            if ($tok.Length -eq 1) { $tok = "${tok}_1" }
        }
        "youtube" {
            $tok = ($tok -replace '[^a-z0-9]', '')
            if ($tok.Length -gt 10) { $tok = $tok.Substring(0, 10) }
            while ($tok.Length -gt 0 -and $tok.Length -lt 3) { $tok += "1" }
        }
        "teams" {
            if ($tok.Length -gt 50) { $tok = $tok.Substring(0, 50).Trim('_') }
        }
    }
    return $tok
}

function Test-IsRandomId {
    param([string]$RawBaseName)
    $clean = Clean-Token -Text $RawBaseName
    if ([string]::IsNullOrWhiteSpace($clean)) { return $true }

    if ($clean -match '^(gemini_generated_image|imagen|dall_e|midjourney|whisk|nano_banana|image|img|download|untitled|screenshot|photo|picture)(_[a-z0-9]+)+$') {
        return $true
    }
    if ($clean -match '^\d{5,}$') { return $true }

    if ($clean -notmatch '_' -and $clean.Length -ge 9 -and $clean -match '[a-z]' -and $clean -match '\d') {
        return $true
    }
    if ($clean -match '^[a-f0-9]{12,}$') { return $true }

    $parts = $clean -split '_'
    $last = $parts[$parts.Count - 1]
    if ($last.Length -ge 8 -and $last -match '[a-z]' -and $last -match '\d') {
        return $true
    }

    return $false
}

function Sync-FolderRenamers {
    param([string]$RootDir)
    $batLauncher = "@echo off`r`npowershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"%LOCALAPPDATA%\AutomaticEmojiCreator\Batch-RenameFolder.ps1`" `"%~dp0.`""
    Get-ChildItem -Path $RootDir -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        Set-Content -Path (Join-Path $_.FullName "Rename-To-Folder.bat") -Value $batLauncher -Encoding ASCII
        Get-ChildItem -Path $_.FullName -Directory -ErrorAction SilentlyContinue | ForEach-Object {
            Set-Content -Path (Join-Path $_.FullName "Rename-To-Folder.bat") -Value $batLauncher -Encoding ASCII
        }
    }
}

function Render-SquareCanvas {
    param([System.Drawing.Bitmap]$SourceBmp, [int]$Size)
    $ratio = [Math]::Min($Size / $SourceBmp.Width, $Size / $SourceBmp.Height)
    $newW = [Math]::Max(1, [int][Math]::Round($SourceBmp.Width * $ratio))
    $newH = [Math]::Max(1, [int][Math]::Round($SourceBmp.Height * $ratio))
    $posX = [int][Math]::Floor(($Size - $newW) / 2)
    $posY = [int][Math]::Floor(($Size - $newH) / 2)

    $canvas = New-Object System.Drawing.Bitmap($Size, $Size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $canvas.SetResolution(96, 96)
    $gfx = [System.Drawing.Graphics]::FromImage($canvas)
    $gfx.Clear([System.Drawing.Color]::Transparent)
    $gfx.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $gfx.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
    $gfx.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $gfx.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
    $gfx.DrawImage($SourceBmp, $posX, $posY, $newW, $newH)
    $gfx.Dispose()
    return $canvas
}

function Save-OptimizedEmoji {
    param(
        [System.Drawing.Bitmap]$SourceBmp,
        [string]$BaseDestPathNoExt,
        [hashtable]$Spec,
        [bool]$HasAlpha
    )
    $maxBytes = [int]$Spec.MaxBytes
    $targetSize = [int]$Spec.Size
    $minSize = [int]$Spec.MinSize

    $canvas = Render-SquareCanvas -SourceBmp $SourceBmp -Size $targetSize
    $ms = New-Object System.IO.MemoryStream
    $canvas.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
    $bytes = $ms.ToArray()
    $ms.Dispose()
    $canvas.Dispose()

    if ($maxBytes -le 0 -or $bytes.Length -le $maxBytes) {
        $outPath = "$BaseDestPathNoExt.png"
        [System.IO.File]::WriteAllBytes($outPath, $bytes)
        return $outPath
    }

    # For opaque images on platforms that accept JPEG, try high-quality JPEG (lighter than PNG)
    if (-not $HasAlpha -and $Spec.AllowJpg) {
        $jpgCodec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' } | Select-Object -First 1
        if ($jpgCodec) {
            $canvas = Render-SquareCanvas -SourceBmp $SourceBmp -Size $targetSize
            foreach ($q in @(95, 90, 85, 80, 75, 70)) {
                $ep = New-Object System.Drawing.Imaging.EncoderParameters(1)
                $ep.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::Quality, [long]$q)
                $msJpg = New-Object System.IO.MemoryStream
                $canvas.Save($msJpg, $jpgCodec, $ep)
                $jpgBytes = $msJpg.ToArray()
                $msJpg.Dispose()
                $ep.Dispose()
                if ($jpgBytes.Length -le $maxBytes) {
                    $canvas.Dispose()
                    $outPath = "$BaseDestPathNoExt.jpg"
                    [System.IO.File]::WriteAllBytes($outPath, $jpgBytes)
                    return $outPath
                }
            }
            $canvas.Dispose()
        }
    }

    # Otherwise step down PNG dimensions within platform minimum to stay under MaxBytes
    $curSize = $targetSize - 16
    while ($curSize -ge $minSize) {
        $c2 = Render-SquareCanvas -SourceBmp $SourceBmp -Size $curSize
        $ms2 = New-Object System.IO.MemoryStream
        $c2.Save($ms2, [System.Drawing.Imaging.ImageFormat]::Png)
        $b2 = $ms2.ToArray()
        $ms2.Dispose()
        $c2.Dispose()
        if ($b2.Length -le $maxBytes -or $curSize -eq $minSize) {
            $outPath = "$BaseDestPathNoExt.png"
            [System.IO.File]::WriteAllBytes($outPath, $b2)
            return $outPath
        }
        $curSize -= 16
        if ($curSize -lt $minSize -and ($curSize + 16) -gt $minSize) { $curSize = $minSize }
    }

    $outPath = "$BaseDestPathNoExt.png"
    [System.IO.File]::WriteAllBytes($outPath, $bytes)
    return $outPath
}

function Show-NewFolderPrompt {
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "New Theme Folder"
    $dlg.Size = New-Object System.Drawing.Size(360, 155)
    $dlg.StartPosition = "CenterScreen"
    $dlg.FormBorderStyle = "FixedDialog"
    $dlg.MaximizeBox = $false
    $dlg.MinimizeBox = $false
    $dlg.TopMost = $true

    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = "Theme folder name (e.g. retro, 8-bit, office):"
    $lbl.Location = New-Object System.Drawing.Point(14, 14)
    $lbl.Size = New-Object System.Drawing.Size(320, 20)
    $dlg.Controls.Add($lbl)

    $txt = New-Object System.Windows.Forms.TextBox
    $txt.Location = New-Object System.Drawing.Point(14, 40)
    $txt.Size = New-Object System.Drawing.Size(316, 24)
    $dlg.Controls.Add($txt)

    $btnOk = New-Object System.Windows.Forms.Button
    $btnOk.Text = "Create"
    $btnOk.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $btnOk.Location = New-Object System.Drawing.Point(170, 78)
    $dlg.AcceptButton = $btnOk
    $dlg.Controls.Add($btnOk)

    $btnCancel = New-Object System.Windows.Forms.Button
    $btnCancel.Text = "Cancel"
    $btnCancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $btnCancel.Location = New-Object System.Drawing.Point(254, 78)
    $dlg.CancelButton = $btnCancel
    $dlg.Controls.Add($btnCancel)

    $dlg.Add_Shown({ $dlg.Activate(); $txt.Focus() })
    $res = $dlg.ShowDialog()
    $val = $txt.Text.Trim()
    $dlg.Dispose()

    if ($res -ne [System.Windows.Forms.DialogResult]::OK -or [string]::IsNullOrWhiteSpace($val)) { return $null }
    $safeFolder = ($val -replace '[\\/:*?"<>|]', '_').Trim('.', ' ')
    if ([string]::IsNullOrWhiteSpace($safeFolder)) { return $null }
    return $safeFolder
}

function Show-NamePrompt {
    param(
        [string]$FileName,
        [string]$DefaultValue,
        [bool]$IsRandomId,
        [string]$ThemePrefix,
        [string]$NamingMode,
        [System.Drawing.Bitmap]$PreviewBmp,
        [int]$Current,
        [int]$Total
    )

    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "Name Emoji ($Current of $Total)"
    $dlg.Size = New-Object System.Drawing.Size(470, 195)
    $dlg.StartPosition = "CenterScreen"
    $dlg.FormBorderStyle = "FixedDialog"
    $dlg.MaximizeBox = $false
    $dlg.MinimizeBox = $false
    $dlg.TopMost = $true
    $dlg.BackColor = [System.Drawing.Color]::FromArgb(32, 32, 32)
    $dlg.ForeColor = [System.Drawing.Color]::White

    $pic = New-Object System.Windows.Forms.PictureBox
    $pic.Location = New-Object System.Drawing.Point(14, 16)
    $pic.Size = New-Object System.Drawing.Size(112, 112)
    $pic.SizeMode = "Zoom"
    $pic.BackColor = [System.Drawing.Color]::FromArgb(48, 48, 48)
    $pic.BorderStyle = "FixedSingle"
    $previewClone = New-Object System.Drawing.Bitmap($PreviewBmp)
    $pic.Image = $previewClone
    $dlg.Controls.Add($pic)

    $lbl = New-Object System.Windows.Forms.Label
    if ($IsRandomId) {
        $lbl.Text = "Random ID detected! Type a name for this sprite:"
        $lbl.ForeColor = [System.Drawing.Color]::FromArgb(241, 196, 15)
    } else {
        $lbl.Text = "File: $FileName"
    }
    $lbl.Location = New-Object System.Drawing.Point(138, 16)
    $lbl.Size = New-Object System.Drawing.Size(305, 22)
    $dlg.Controls.Add($lbl)

    $txt = New-Object System.Windows.Forms.TextBox
    $txt.Text = if ($IsRandomId) { "" } else { $DefaultValue }
    $txt.Location = New-Object System.Drawing.Point(138, 42)
    $txt.Size = New-Object System.Drawing.Size(302, 24)
    $dlg.Controls.Add($txt)

    $lblHint = New-Object System.Windows.Forms.Label
    $lblHint.Location = New-Object System.Drawing.Point(138, 72)
    $lblHint.Size = New-Object System.Drawing.Size(302, 20)
    $lblHint.ForeColor = [System.Drawing.Color]::FromArgb(175, 175, 175)
    $dlg.Controls.Add($lblHint)

    $updateHint = {
        $rawTok = if ([string]::IsNullOrWhiteSpace($ThemePrefix)) { $txt.Text } else { "${ThemePrefix}_$($txt.Text)" }
        $tok = Clean-Token -Text $rawTok -NamingMode $NamingMode
        if ([string]::IsNullOrWhiteSpace($tok)) { $tok = "emoji" }
        $lblHint.Text = "Saves as: $tok.png"
    }
    & $updateHint
    $txt.Add_TextChanged($updateHint)

    $btnOk = New-Object System.Windows.Forms.Button
    $btnOk.Text = "Save"
    $btnOk.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $btnOk.Location = New-Object System.Drawing.Point(272, 106)
    $btnOk.Size = New-Object System.Drawing.Size(78, 28)
    $btnOk.BackColor = [System.Drawing.Color]::FromArgb(39, 174, 96)
    $btnOk.FlatStyle = "Flat"
    $dlg.AcceptButton = $btnOk
    $dlg.Controls.Add($btnOk)

    $btnCancel = New-Object System.Windows.Forms.Button
    $btnCancel.Text = "Stop Batch"
    $btnCancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $btnCancel.Location = New-Object System.Drawing.Point(358, 106)
    $btnCancel.Size = New-Object System.Drawing.Size(82, 28)
    $btnCancel.BackColor = [System.Drawing.Color]::FromArgb(65, 65, 65)
    $btnCancel.FlatStyle = "Flat"
    $dlg.CancelButton = $btnCancel
    $dlg.Controls.Add($btnCancel)

    $dlg.Add_Shown({ $dlg.Activate(); $txt.SelectAll(); $txt.Focus() })
    $res = $dlg.ShowDialog()
    $val = $txt.Text
    $pic.Image = $null
    $previewClone.Dispose()
    $dlg.Dispose()

    if ($res -ne [System.Windows.Forms.DialogResult]::OK) { return $null }
    return $val
}

function Convert-SingleImage {
    param(
        [string]$file,
        [int]$index,
        [int]$total,
        [string]$TargetDir,
        [string]$ThemePrefix,
        [hashtable]$Spec,
        [bool]$DeferRename
    )
    if (-not (Test-Path $file -PathType Leaf)) { return "skip" }

    $ext = [System.IO.Path]::GetExtension($file).ToLowerInvariant()
    if ($ext -notin @('.png', '.jpg', '.jpeg', '.gif', '.bmp', '.tif', '.tiff')) {
        [System.Windows.Forms.MessageBox]::Show("Skipped unsupported format ($ext): $([System.IO.Path]::GetFileName($file))`nConvert WebP/AVIF to PNG or JPG first.", "Automatic Emoji Creator")
        return "skip"
    }

    $src = $null
    $preview = $null
    try {
        $loaded = [System.Drawing.Image]::FromFile($file)
        $rawBmp = New-Object System.Drawing.Bitmap($loaded.Width, $loaded.Height, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $gTmp = [System.Drawing.Graphics]::FromImage($rawBmp)
        $gTmp.DrawImage($loaded, 0, 0, $loaded.Width, $loaded.Height)
        $gTmp.Dispose(); $loaded.Dispose()

        $rect = New-Object System.Drawing.Rectangle(0, 0, $rawBmp.Width, $rawBmp.Height)
        $bmpData = $rawBmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $stride = $bmpData.Stride
        $byteCount = [Math]::Abs($stride) * $rawBmp.Height
        $bytes = New-Object byte[] $byteCount
        [System.Runtime.InteropServices.Marshal]::Copy($bmpData.Scan0, $bytes, 0, $byteCount)
        $rawBmp.UnlockBits($bmpData)

        $hasAlpha = $false
        for ($y = 0; $y -lt $rawBmp.Height -and -not $hasAlpha; $y++) {
            $rowOffset = $y * $stride
            for ($x = 0; $x -lt $rawBmp.Width; $x++) {
                if ($bytes[$rowOffset + ($x * 4) + 3] -lt 250) { $hasAlpha = $true; break }
            }
        }

        $bgB = $bytes[0]; $bgG = $bytes[1]; $bgR = $bytes[2]
        $minX = $rawBmp.Width; $minY = $rawBmp.Height; $maxX = -1; $maxY = -1

        for ($y = 0; $y -lt $rawBmp.Height; $y++) {
            $rowOffset = $y * $stride
            for ($x = 0; $x -lt $rawBmp.Width; $x++) {
                $idx = $rowOffset + ($x * 4)
                $keep = $false
                if ($hasAlpha) {
                    if ($bytes[$idx + 3] -gt 35) { $keep = $true }
                } else {
                    $diff = [Math]::Abs($bytes[$idx] - $bgB) + [Math]::Abs($bytes[$idx + 1] - $bgG) + [Math]::Abs($bytes[$idx + 2] - $bgR)
                    if ($diff -gt 30) { $keep = $true }
                }
                if ($keep) {
                    if ($x -lt $minX) { $minX = $x }
                    if ($x -gt $maxX) { $maxX = $x }
                    if ($y -lt $minY) { $minY = $y }
                    if ($y -gt $maxY) { $maxY = $y }
                }
            }
        }

        if ($maxX -ge $minX -and $maxY -ge $minY) {
            $cropRect = New-Object System.Drawing.Rectangle($minX, $minY, ($maxX - $minX + 1), ($maxY - $minY + 1))
            $src = $rawBmp.Clone($cropRect, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
            $rawBmp.Dispose()
        } else {
            $src = $rawBmp
        }

        $rawName = [System.IO.Path]::GetFileNameWithoutExtension($file)
        $isRandom = Test-IsRandomId -RawBaseName $rawName
        $defaultName = Clean-Token -Text $rawName -NamingMode $Spec.Naming
        if ([string]::IsNullOrWhiteSpace($defaultName)) { $defaultName = 'emoji' }

        if ($DeferRename) {
            $cleanName = if ($isRandom) { "unnamed" } else { $defaultName }
        } else {
            $preview = Render-SquareCanvas -SourceBmp $src -Size 112
            $userInput = Show-NamePrompt -FileName $rawName -DefaultValue $defaultName -IsRandomId $isRandom -ThemePrefix $ThemePrefix -NamingMode $Spec.Naming -PreviewBmp $preview -Current $index -Total $total
            $preview.Dispose(); $preview = $null
            if ($null -eq $userInput) {
                $src.Dispose()
                return "abort"
            }
            if ([string]::IsNullOrWhiteSpace($userInput)) {
                $userInput = if ($isRandom) { "emoji" } else { $defaultName }
            }
            $combined = if ([string]::IsNullOrWhiteSpace($ThemePrefix) -or $userInput.StartsWith("${ThemePrefix}_")) { $userInput } else { "${ThemePrefix}_${userInput}" }
            $cleanName = Clean-Token -Text $combined -NamingMode $Spec.Naming
            if ([string]::IsNullOrWhiteSpace($cleanName)) { $cleanName = 'emoji' }
        }

        if ($DeferRename -and -not [string]::IsNullOrWhiteSpace($ThemePrefix) -and -not $cleanName.StartsWith("${ThemePrefix}_")) {
            $cleanName = Clean-Token -Text "${ThemePrefix}_${cleanName}" -NamingMode $Spec.Naming
        }

        $baseDest = Join-Path $TargetDir $cleanName
        $counter = 2
        while ((Test-Path "$baseDest.png") -or (Test-Path "$baseDest.jpg")) {
            $baseDest = Join-Path $TargetDir "$($cleanName)_$counter"
            $counter++
        }

        [void](Save-OptimizedEmoji -SourceBmp $src -BaseDestPathNoExt $baseDest -Spec $Spec -HasAlpha $hasAlpha)
        $src.Dispose()
        return "ok"
    } catch {
        if ($preview) { $preview.Dispose() }
        if ($src) { $src.Dispose() }
        [System.Windows.Forms.MessageBox]::Show("Failed on $file : $_", "Automatic Emoji Creator")
        return "skip"
    }
}

$script:PendingFiles = @()
if ($Files -and $Files.Count -gt 0) {
    $script:PendingFiles = @($Files | Where-Object { Test-Path $_ -PathType Leaf })
}

$form = New-Object System.Windows.Forms.Form
$form.Text = "Automatic Emoji Creator"
$form.Size = New-Object System.Drawing.Size(460, 340)
$form.StartPosition = "CenterScreen"
$form.AllowDrop = $true
$form.TopMost = $true
$form.BackColor = [System.Drawing.Color]::FromArgb(30, 30, 30)
$form.ForeColor = [System.Drawing.Color]::White

$topPanel = New-Object System.Windows.Forms.Panel
$topPanel.Dock = "Top"
$topPanel.Height = 132
$topPanel.BackColor = [System.Drawing.Color]::FromArgb(38, 38, 38)
$form.Controls.Add($topPanel)

$lblPlatform = New-Object System.Windows.Forms.Label
$lblPlatform.Text = "Platform:"
$lblPlatform.Location = New-Object System.Drawing.Point(14, 14)
$lblPlatform.Size = New-Object System.Drawing.Size(92, 22)
$topPanel.Controls.Add($lblPlatform)

$cmbPlatform = New-Object System.Windows.Forms.ComboBox
$cmbPlatform.Location = New-Object System.Drawing.Point(110, 11)
$cmbPlatform.Size = New-Object System.Drawing.Size(322, 24)
$cmbPlatform.DropDownStyle = "DropDownList"
$cmbPlatform.BackColor = [System.Drawing.Color]::FromArgb(52, 52, 52)
$cmbPlatform.ForeColor = [System.Drawing.Color]::White
foreach ($pKey in $PlatformSpecs.Keys) { [void]$cmbPlatform.Items.Add($pKey) }
$cmbPlatform.SelectedIndex = 0
$topPanel.Controls.Add($cmbPlatform)

$lblSpec = New-Object System.Windows.Forms.Label
$lblSpec.Location = New-Object System.Drawing.Point(110, 38)
$lblSpec.Size = New-Object System.Drawing.Size(322, 18)
$lblSpec.ForeColor = [System.Drawing.Color]::FromArgb(144, 202, 249)
$topPanel.Controls.Add($lblSpec)

$lblFolder = New-Object System.Windows.Forms.Label
$lblFolder.Text = "Theme Folder:"
$lblFolder.Location = New-Object System.Drawing.Point(14, 66)
$lblFolder.Size = New-Object System.Drawing.Size(92, 22)
$topPanel.Controls.Add($lblFolder)

$cmbFolder = New-Object System.Windows.Forms.ComboBox
$cmbFolder.Location = New-Object System.Drawing.Point(110, 63)
$cmbFolder.Size = New-Object System.Drawing.Size(322, 24)
$cmbFolder.DropDownStyle = "DropDownList"
$cmbFolder.BackColor = [System.Drawing.Color]::FromArgb(52, 52, 52)
$cmbFolder.ForeColor = [System.Drawing.Color]::White
$topPanel.Controls.Add($cmbFolder)

$chkBatch = New-Object System.Windows.Forms.CheckBox
$chkBatch.Text = "Batch rename with thumbnail table at end (best for 10+ random-ID files)"
$chkBatch.Location = New-Object System.Drawing.Point(14, 98)
$chkBatch.Size = New-Object System.Drawing.Size(425, 22)
$chkBatch.ForeColor = [System.Drawing.Color]::FromArgb(200, 230, 201)
$topPanel.Controls.Add($chkBatch)

$script:lastFolderIdx = 0
function Get-PlatformDir {
    $plat = [string]$cmbPlatform.SelectedItem
    $pDir = Join-Path $outDir $plat
    if (-not (Test-Path $pDir)) { New-Item -ItemType Directory -Force -Path $pDir | Out-Null }
    return $pDir
}

function Populate-Folders {
    param([string]$SelectName)
    $pDir = Get-PlatformDir
    $plat = [string]$cmbPlatform.SelectedItem
    $lblSpec.Text = "Spec: $($PlatformSpecs[$plat].Hint)"
    $cmbFolder.Items.Clear()
    [void]$cmbFolder.Items.Add("$plat (Root - no prefix)")
    $subs = Get-ChildItem -Path $pDir -Directory -ErrorAction SilentlyContinue | Sort-Object Name
    $selIdx = 0
    $idx = 1
    foreach ($s in $subs) {
        [void]$cmbFolder.Items.Add($s.Name)
        if ($SelectName -and $s.Name -eq $SelectName) { $selIdx = $idx }
        $idx++
    }
    [void]$cmbFolder.Items.Add("+ New Theme Folder...")
    $cmbFolder.SelectedIndex = $selIdx
    $script:lastFolderIdx = $selIdx
}
Populate-Folders -SelectName ""

$cmbPlatform.Add_SelectedIndexChanged({ Populate-Folders -SelectName "" })

$cmbFolder.Add_SelectedIndexChanged({
    if ($cmbFolder.SelectedItem -eq "+ New Theme Folder...") {
        $newFolder = Show-NewFolderPrompt
        if ($newFolder) {
            $newPath = Join-Path (Get-PlatformDir) $newFolder
            if (-not (Test-Path $newPath)) { New-Item -ItemType Directory -Force -Path $newPath | Out-Null }
            Sync-FolderRenamers -RootDir $outDir
            Populate-Folders -SelectName $newFolder
        } else {
            $cmbFolder.SelectedIndex = $script:lastFolderIdx
        }
    } else {
        $script:lastFolderIdx = $cmbFolder.SelectedIndex
    }
})

$label = New-Object System.Windows.Forms.Label
$label.Dock = "Fill"
$label.TextAlign = "MiddleCenter"
$label.Font = New-Object System.Drawing.Font("Segoe UI", 10.5, [System.Drawing.FontStyle]::Bold)
$form.Controls.Add($label)
$label.BringToFront()

$btnConvertQueued = New-Object System.Windows.Forms.Button
$btnConvertQueued.Text = "Convert Dropped File(s)"
$btnConvertQueued.Dock = "Bottom"
$btnConvertQueued.Height = 36
$btnConvertQueued.BackColor = [System.Drawing.Color]::FromArgb(39, 174, 96)
$btnConvertQueued.FlatStyle = "Flat"
$btnConvertQueued.Visible = ($script:PendingFiles.Count -gt 0)
$form.Controls.Add($btnConvertQueued)

if ($script:PendingFiles.Count -gt 0) {
    $label.Text = "$($script:PendingFiles.Count) file(s) ready.`nSelect your Platform above and click Convert!"
} else {
    $label.Text = "Select Platform Above, Then`nDrag & Drop 1 or 50+ Images Here"
}

function Run-BatchConversion {
    param([string[]]$Paths)
    $plat = [string]$cmbPlatform.SelectedItem
    $spec = $PlatformSpecs[$plat]
    $pDir = Get-PlatformDir
    $selText = [string]$cmbFolder.SelectedItem
    if ($cmbFolder.SelectedIndex -le 0) {
        $targetDir = $pDir
        $themePrefix = ""
    } else {
        $targetDir = Join-Path $pDir $selText
        if (-not (Test-Path $targetDir)) { New-Item -ItemType Directory -Force -Path $targetDir | Out-Null }
        $themePrefix = Clean-Token -Text $selText -NamingMode $spec.Naming
    }

    $defer = $chkBatch.Checked
    $label.Text = "Processing $($Paths.Count) image(s) for $plat..."
    $form.Refresh()
    $anyDone = $false
    for ($i = 0; $i -lt $Paths.Count; $i++) {
        $status = Convert-SingleImage -file $Paths[$i] -index ($i + 1) -total $Paths.Count -TargetDir $targetDir -ThemePrefix $themePrefix -Spec $spec -DeferRename $defer
        if ($status -eq "ok") { $anyDone = $true }
        if ($status -eq "abort") { break }
    }
    Sync-FolderRenamers -RootDir $outDir
    $label.Text = "Done! Drop more images or close window."

    if ($anyDone) {
        if ($defer) {
            $renamerScript = Join-Path $env:LOCALAPPDATA 'AutomaticEmojiCreator\Batch-RenameFolder.ps1'
            Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$renamerScript`" -TargetFolder `"$targetDir`""
        } else {
            Start-Process explorer.exe $targetDir
        }
    }
}

$btnConvertQueued.Add_Click({
    if ($script:PendingFiles.Count -gt 0) {
        $queued = $script:PendingFiles
        $script:PendingFiles = @()
        $btnConvertQueued.Visible = $false
        Run-BatchConversion -Paths $queued
    }
})

$form.Add_DragEnter({
    if ($_.Data.GetDataPresent([System.Windows.Forms.DataFormats]::FileDrop)) {
        $_.Effect = [System.Windows.Forms.DragDropEffects]::Copy
    }
})

$form.Add_DragDrop({
    $dropped = $_.Data.GetData([System.Windows.Forms.DataFormats]::FileDrop)
    $script:PendingFiles = @()
    $btnConvertQueued.Visible = $false
    Run-BatchConversion -Paths $dropped
})

[void]$form.ShowDialog()
'@

$renamerPsScript = @'
param([string]$TargetFolder)

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

if ([string]::IsNullOrWhiteSpace($TargetFolder)) {
    $TargetFolder = Join-Path ([Environment]::GetFolderPath('MyPictures')) 'Automatic Emoji Creator'
}
$TargetFolder = $TargetFolder.TrimEnd('\', '/')
if (-not (Test-Path $TargetFolder -PathType Container)) {
    [System.Windows.Forms.MessageBox]::Show("Folder not found: $TargetFolder", "Theme Batch Renamer")
    exit
}

function Clean-Token {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return "" }
    return ((($Text -replace '[^a-zA-Z0-9_]', '_') -replace '_+', '_').Trim('_')).ToLowerInvariant()
}

function Test-IsRandomId {
    param([string]$RawBaseName)
    $clean = Clean-Token -Text $RawBaseName
    if ([string]::IsNullOrWhiteSpace($clean)) { return $true }

    if ($clean -match '^(gemini_generated_image|imagen|dall_e|midjourney|whisk|nano_banana|image|img|download|untitled|screenshot|photo|picture)(_[a-z0-9]+)+$') {
        return $true
    }
    if ($clean -match '^\d{5,}$') { return $true }

    if ($clean -notmatch '_' -and $clean.Length -ge 9 -and $clean -match '[a-z]' -and $clean -match '\d') {
        return $true
    }
    if ($clean -match '^[a-f0-9]{12,}$') { return $true }

    $parts = $clean -split '_'
    $last = $parts[$parts.Count - 1]
    if ($last.Length -ge 8 -and $last -match '[a-z]' -and $last -match '\d') {
        return $true
    }

    return $false
}

$folderLeaf = Split-Path $TargetFolder -Leaf
$platformNames = @('Automatic Emoji Creator', 'Microsoft Teams', 'Slack', 'Discord', 'Google Chat', 'Twitch', 'YouTube', 'Telegram', 'Custom')
$defaultTheme = Clean-Token -Text $folderLeaf
if ([string]::IsNullOrWhiteSpace($defaultTheme) -or ($folderLeaf -in $platformNames)) {
    $defaultTheme = ""
}

$imgFiles = Get-ChildItem -Path $TargetFolder -File | Where-Object {
    $_.Extension.ToLowerInvariant() -in @('.png', '.jpg', '.jpeg', '.gif', '.bmp')
} | Sort-Object Name

$prefixCounts = @{}
foreach ($f in $imgFiles) {
    $parts = $f.BaseName.ToLowerInvariant() -split '_'
    if ($parts.Count -ge 3) {
        $twoPart = "$($parts[0])_$($parts[1])_"
        $prefixCounts[$twoPart] = [int]$prefixCounts[$twoPart] + 1
    }
}
$sharedPrefixes = @($prefixCounts.Keys | Where-Object { $prefixCounts[$_] -ge 2 } | Sort-Object { $_.Length } -Descending)
$knownMultiPrefixes = @('8_bit_', '16_bit_', '32_bit_', '64_bit_', 'pixel_art_', 'line_art_', 'flat_art_', '3d_render_')

function Get-SubjectName {
    param([string]$BaseName, [string]$ExtraStrip)

    $clean = Clean-Token -Text $BaseName
    if ([string]::IsNullOrWhiteSpace($clean)) { return "" }

    if (Test-IsRandomId -RawBaseName $clean) { return "" }

    if (-not [string]::IsNullOrWhiteSpace($ExtraStrip)) {
        $stripTok = (Clean-Token -Text $ExtraStrip) + "_"
        if ($clean.StartsWith($stripTok) -and $clean.Length -gt $stripTok.Length) {
            $clean = $clean.Substring($stripTok.Length)
        }
    } else {
        $matched = $false
        foreach ($sp in $sharedPrefixes) {
            if ($clean.StartsWith($sp) -and $clean.Length -gt $sp.Length) {
                $clean = $clean.Substring($sp.Length)
                $matched = $true
                break
            }
        }
        if (-not $matched) {
            foreach ($kp in $knownMultiPrefixes) {
                if ($clean.StartsWith($kp) -and $clean.Length -gt $kp.Length) {
                    $clean = $clean.Substring($kp.Length)
                    $matched = $true
                    break
                }
            }
        }
        if (-not $matched) {
            $firstUnder = $clean.IndexOf('_')
            if ($firstUnder -gt 0 -and $firstUnder -lt ($clean.Length - 1)) {
                $clean = $clean.Substring($firstUnder + 1)
            }
        }
    }

    if ($clean -match '^unnamed(_\d+)?$' -or (Test-IsRandomId -RawBaseName $clean)) { return "" }
    return $clean
}

$form = New-Object System.Windows.Forms.Form
$form.Text = "Batch Theme Renamer - Folder: $folderLeaf"
$form.Size = New-Object System.Drawing.Size(700, 520)
$form.StartPosition = "CenterScreen"
$form.TopMost = $true
$form.BackColor = [System.Drawing.Color]::FromArgb(30, 30, 30)
$form.ForeColor = [System.Drawing.Color]::White

$lblTheme = New-Object System.Windows.Forms.Label
$lblTheme.Text = "New Theme Prefix (from folder):"
$lblTheme.Location = New-Object System.Drawing.Point(14, 15)
$lblTheme.Size = New-Object System.Drawing.Size(210, 20)
$form.Controls.Add($lblTheme)

$txtTheme = New-Object System.Windows.Forms.TextBox
$txtTheme.Text = $defaultTheme
$txtTheme.Location = New-Object System.Drawing.Point(14, 38)
$txtTheme.Size = New-Object System.Drawing.Size(220, 24)
$form.Controls.Add($txtTheme)

$lblStrip = New-Object System.Windows.Forms.Label
$lblStrip.Text = "Extra Old Prefix to Strip (optional):"
$lblStrip.Location = New-Object System.Drawing.Point(255, 15)
$lblStrip.Size = New-Object System.Drawing.Size(230, 20)
$form.Controls.Add($lblStrip)

$txtStrip = New-Object System.Windows.Forms.TextBox
$txtStrip.Text = ""
$txtStrip.Location = New-Object System.Drawing.Point(255, 38)
$txtStrip.Size = New-Object System.Drawing.Size(220, 24)
$form.Controls.Add($txtStrip)

$grid = New-Object System.Windows.Forms.DataGridView
$grid.Location = New-Object System.Drawing.Point(14, 74)
$grid.Size = New-Object System.Drawing.Size(656, 350)
$grid.AllowUserToAddRows = $false
$grid.AllowUserToDeleteRows = $false
$grid.RowHeadersVisible = $false
$grid.RowTemplate.Height = 56
$grid.EditMode = "EditOnEnter"
$grid.BackgroundColor = [System.Drawing.Color]::FromArgb(42, 42, 42)
$grid.DefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(42, 42, 42)
$grid.DefaultCellStyle.ForeColor = [System.Drawing.Color]::White
$grid.DefaultCellStyle.SelectionBackColor = [System.Drawing.Color]::FromArgb(46, 125, 80)
$grid.ColumnHeadersDefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(25, 25, 25)
$grid.ColumnHeadersDefaultCellStyle.ForeColor = [System.Drawing.Color]::White
$grid.EnableHeadersVisualStyles = $false
$grid.AutoSizeColumnsMode = "Fill"

$colImg = New-Object System.Windows.Forms.DataGridViewImageColumn
$colImg.HeaderText = "Preview"
$colImg.ImageLayout = [System.Windows.Forms.DataGridViewImageCellLayout]::Zoom
$colImg.ReadOnly = $true
$colImg.AutoSizeMode = "None"
$colImg.Width = 64
[void]$grid.Columns.Add($colImg)

$colOld = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$colOld.HeaderText = "Current File"
$colOld.ReadOnly = $true
[void]$grid.Columns.Add($colOld)

$colSubj = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$colSubj.HeaderText = "Subject (Click to edit)"
$colSubj.ReadOnly = $false
[void]$grid.Columns.Add($colSubj)

$colNew = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$colNew.HeaderText = "New File Name (Click to edit)"
$colNew.ReadOnly = $false
[void]$grid.Columns.Add($colNew)

$form.Controls.Add($grid)

$script:isUpdating = $false
$script:thumbList = @()
$normalCellColor = [System.Drawing.Color]::FromArgb(42, 42, 42)
$needsNameCellColor = [System.Drawing.Color]::FromArgb(72, 58, 24)

foreach ($f in $imgFiles) {
    $thumbBmp = $null
    try {
        $rawBytes = [System.IO.File]::ReadAllBytes($f.FullName)
        $ms = New-Object System.IO.MemoryStream(,$rawBytes)
        $tmpImg = [System.Drawing.Image]::FromStream($ms)
        $thumbBmp = New-Object System.Drawing.Bitmap($tmpImg)
        $tmpImg.Dispose()
        $ms.Dispose()
        $script:thumbList += $thumbBmp
    } catch {
        $thumbBmp = New-Object System.Drawing.Bitmap(32, 32)
        $script:thumbList += $thumbBmp
    }

    $subj = Get-SubjectName -BaseName $f.BaseName -ExtraStrip ""
    $dispSubj = if ([string]::IsNullOrWhiteSpace($subj)) { "emoji" } else { $subj }
    $newBase = if ([string]::IsNullOrWhiteSpace($defaultTheme)) { $dispSubj } else { "${defaultTheme}_${dispSubj}" }
    $newFile = "$newBase$($f.Extension.ToLowerInvariant())"
    $rowIdx = $grid.Rows.Add($thumbBmp, $f.Name, $subj, $newFile)
    if ([string]::IsNullOrWhiteSpace($subj)) {
        $grid.Rows[$rowIdx].Cells[2].Style.BackColor = $needsNameCellColor
    }
    $grid.Rows[$rowIdx].Tag = [PSCustomObject]@{
        FileObj    = $f
        CustomSubj = $false
        CustomFull = $false
    }
}

$form.Add_FormClosed({
    foreach ($b in $script:thumbList) {
        if ($b) { $b.Dispose() }
    }
})

function Refresh-Preview {
    $script:isUpdating = $true
    $theme = Clean-Token -Text $txtTheme.Text
    $extra = $txtStrip.Text

    for ($r = 0; $r -lt $grid.Rows.Count; $r++) {
        $row = $grid.Rows[$r]
        $meta = $row.Tag
        if ($meta.CustomFull) { continue }

        if (-not $meta.CustomSubj) {
            $subj = Get-SubjectName -BaseName $meta.FileObj.BaseName -ExtraStrip $extra
            $row.Cells[2].Value = $subj
        } else {
            $subj = Clean-Token -Text ([string]$row.Cells[2].Value)
        }

        $row.Cells[2].Style.BackColor = if ([string]::IsNullOrWhiteSpace($subj)) { $needsNameCellColor } else { $normalCellColor }
        $dispSubj = if ([string]::IsNullOrWhiteSpace($subj)) { "emoji" } else { $subj }
        $newBase = if ([string]::IsNullOrWhiteSpace($theme)) { $dispSubj } else { "${theme}_${dispSubj}" }
        $row.Cells[3].Value = "$newBase$($meta.FileObj.Extension.ToLowerInvariant())"
    }
    $script:isUpdating = $false
}

$grid.Add_CellValueChanged({
    param($sender, $e)
    if ($script:isUpdating -or $e.RowIndex -lt 0) { return }
    $script:isUpdating = $true

    $row = $grid.Rows[$e.RowIndex]
    $meta = $row.Tag
    $ext = $meta.FileObj.Extension.ToLowerInvariant()
    $theme = Clean-Token -Text $txtTheme.Text

    if ($e.ColumnIndex -eq 2) {
        $editedSubj = Clean-Token -Text ([string]$row.Cells[2].Value)
        $row.Cells[2].Value = $editedSubj
        $row.Cells[2].Style.BackColor = if ([string]::IsNullOrWhiteSpace($editedSubj)) { $needsNameCellColor } else { $normalCellColor }
        $meta.CustomSubj = $true
        $meta.CustomFull = $false
        $dispSubj = if ([string]::IsNullOrWhiteSpace($editedSubj)) { "emoji" } else { $editedSubj }
        $newBase = if ([string]::IsNullOrWhiteSpace($theme)) { $dispSubj } else { "${theme}_${dispSubj}" }
        $row.Cells[3].Value = "$newBase$ext"
    } elseif ($e.ColumnIndex -eq 3) {
        $rawFull = [string]$row.Cells[3].Value
        $editedBase = Clean-Token -Text ([System.IO.Path]::GetFileNameWithoutExtension($rawFull))
        if ([string]::IsNullOrWhiteSpace($editedBase)) { $editedBase = "emoji" }
        $row.Cells[3].Value = "$editedBase$ext"
        $meta.CustomFull = $true
    }

    $script:isUpdating = $false
})

$txtTheme.Add_TextChanged({ Refresh-Preview })
$txtStrip.Add_TextChanged({ Refresh-Preview })

$btnSync = New-Object System.Windows.Forms.Button
$btnSync.Text = "Copy Renamer to Subfolders"
$btnSync.Location = New-Object System.Drawing.Point(14, 436)
$btnSync.Size = New-Object System.Drawing.Size(185, 32)
$btnSync.BackColor = [System.Drawing.Color]::FromArgb(55, 55, 55)
$btnSync.FlatStyle = "Flat"
$btnSync.Add_Click({
    $batLauncher = "@echo off`r`npowershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"%LOCALAPPDATA%\AutomaticEmojiCreator\Batch-RenameFolder.ps1`" `"%~dp0.`""
    $subs = Get-ChildItem -Path $TargetFolder -Directory
    if ($subs.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show("No subfolders found inside:`n$TargetFolder", "Theme Batch Renamer")
        return
    }
    foreach ($s in $subs) {
        Set-Content -Path (Join-Path $s.FullName "Rename-To-Folder.bat") -Value $batLauncher -Encoding ASCII
    }
    [System.Windows.Forms.MessageBox]::Show("Copied Rename-To-Folder.bat into $($subs.Count) subfolder(s)!", "Theme Batch Renamer")
})
$form.Controls.Add($btnSync)

$btnRun = New-Object System.Windows.Forms.Button
$btnRun.Text = "Rename All ($($imgFiles.Count) files)"
$btnRun.Location = New-Object System.Drawing.Point(425, 436)
$btnRun.Size = New-Object System.Drawing.Size(155, 32)
$btnRun.BackColor = [System.Drawing.Color]::FromArgb(39, 174, 96)
$btnRun.FlatStyle = "Flat"
$btnRun.Add_Click({
    if ($grid.Rows.Count -eq 0) { return }
    $grid.EndEdit()

    $plan = @()
    $usedNames = @{}

    for ($r = 0; $r -lt $grid.Rows.Count; $r++) {
        $oldName = [string]$grid.Rows[$r].Cells[1].Value
        $rawTarget = [string]$grid.Rows[$r].Cells[3].Value
        $ext = [System.IO.Path]::GetExtension($oldName).ToLowerInvariant()
        $targetBase = Clean-Token -Text ([System.IO.Path]::GetFileNameWithoutExtension($rawTarget))
        if ([string]::IsNullOrWhiteSpace($targetBase)) { $targetBase = "emoji" }

        $candidate = "$targetBase$ext"
        $counter = 2
        while ($usedNames.ContainsKey($candidate.ToLowerInvariant())) {
            $candidate = "${targetBase}_${counter}$ext"
            $counter++
        }
        $usedNames[$candidate.ToLowerInvariant()] = $true

        $plan += [PSCustomObject]@{
            OldPath   = Join-Path $TargetFolder $oldName
            TempPath  = Join-Path $TargetFolder ("__tmp_" + [Guid]::NewGuid().ToString("N") + $ext)
            FinalPath = Join-Path $TargetFolder $candidate
        }
    }

    foreach ($item in $plan) {
        Move-Item -LiteralPath $item.OldPath -Destination $item.TempPath -Force
    }
    foreach ($item in $plan) {
        Move-Item -LiteralPath $item.TempPath -Destination $item.FinalPath -Force
    }

    [System.Windows.Forms.MessageBox]::Show("Renamed $($plan.Count) file(s) to match theme!", "Theme Batch Renamer")
    $form.Close()
})
$form.Controls.Add($btnRun)

$btnClose = New-Object System.Windows.Forms.Button
$btnClose.Text = "Close"
$btnClose.Location = New-Object System.Drawing.Point(590, 436)
$btnClose.Size = New-Object System.Drawing.Size(80, 32)
$btnClose.BackColor = [System.Drawing.Color]::FromArgb(55, 55, 55)
$btnClose.FlatStyle = "Flat"
$btnClose.Add_Click({ $form.Close() })
$form.Controls.Add($btnClose)

[void]$form.ShowDialog()
'@

$setupScript = @'
Add-Type -AssemblyName System.Drawing
$installDir = Join-Path $env:LOCALAPPDATA 'AutomaticEmojiCreator'
if (-not (Test-Path $installDir)) { New-Item -ItemType Directory -Force -Path $installDir | Out-Null }

$outDir = Join-Path ([Environment]::GetFolderPath('MyPictures')) 'Automatic Emoji Creator'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$icoPath = Join-Path $installDir 'chameleon.ico'
$embeddedPng = Join-Path $installDir 'chameleon_source.png'
$oldOutDir = Join-Path ([Environment]::GetFolderPath('MyPictures')) 'Teams Emojis'
$localCandidates = @(
    (Join-Path $outDir 'Microsoft Teams\pixel\pixel_chamelon.png'),
    (Join-Path $outDir 'Microsoft Teams\pixel\pixel_chameleon.png'),
    (Join-Path $oldOutDir 'pixel\pixel_chamelon.png'),
    (Join-Path $oldOutDir 'pixel\pixel_chameleon.png'),
    $embeddedPng
)
$srcIconFile = $localCandidates | Where-Object { Test-Path $_ -PathType Leaf } | Select-Object -First 1

$bmp = New-Object System.Drawing.Bitmap(128, 128)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.Clear([System.Drawing.Color]::Transparent)

if ($srcIconFile) {
    $rawBytes = [System.IO.File]::ReadAllBytes($srcIconFile)
    $msIn = New-Object System.IO.MemoryStream(,$rawBytes)
    $loadedIcon = [System.Drawing.Image]::FromStream($msIn)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
    $g.DrawImage($loadedIcon, 0, 0, 128, 128)
    $loadedIcon.Dispose()
    $msIn.Dispose()
} else {
    $g.SmoothingMode = 'AntiAlias'
    $green = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(46, 204, 113))
    $dark = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(24, 106, 59))
    $g.FillEllipse($green, 20, 36, 76, 52)
    $g.FillEllipse($green, 76, 24, 44, 44)
    $g.FillEllipse($dark, 8, 64, 32, 32)
    $g.FillEllipse($green, 16, 72, 20, 20)
    $g.FillRectangle($dark, 44, 80, 12, 24)
    $g.FillRectangle($dark, 76, 80, 12, 24)
    $g.FillEllipse([System.Drawing.Brushes]::White, 92, 32, 20, 20)
    $g.FillEllipse([System.Drawing.Brushes]::Black, 100, 36, 8, 8)
}
$g.Dispose()

$ms = New-Object System.IO.MemoryStream
$bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
$pngBytes = $ms.ToArray()
$fs = [System.IO.File]::Create($icoPath)
$bw = New-Object System.IO.BinaryWriter($fs)
$bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]1)
$bw.Write([byte]128); $bw.Write([byte]128); $bw.Write([byte]0); $bw.Write([byte]0)
$bw.Write([uint16]1); $bw.Write([uint16]32)
$bw.Write([uint32]$pngBytes.Length); $bw.Write([uint32]22)
$bw.Write($pngBytes)
$bw.Close(); $fs.Close(); $ms.Dispose(); $bmp.Dispose()

param([switch]$PackageOnly)

$desk = [Environment]::GetFolderPath('Desktop')
$lnkPath = Join-Path $desk 'Automatic Emoji Creator.lnk'
$wsh = New-Object -ComObject WScript.Shell
$sc = $wsh.CreateShortcut($lnkPath)
$sc.TargetPath = 'powershell.exe'
$sc.Arguments = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $installDir + '\Convert-Emoji.ps1"'
$sc.IconLocation = "$icoPath,0"
$sc.Description = 'Drop images or double-click to create platform-ready emojis'
$sc.Save()

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class ShellNotify {
    [DllImport("shell32.dll")]
    public static extern void SHChangeNotify(int wEventId, int uFlags, IntPtr dwItem1, IntPtr dwItem2);
}
"@
[ShellNotify]::SHChangeNotify(0x08000000, 0x0000, [IntPtr]::Zero, [IntPtr]::Zero)
'@

$utf8Bom = New-Object System.Text.UTF8Encoding($true)
$b64Main = [Convert]::ToBase64String($utf8Bom.GetPreamble() + $utf8Bom.GetBytes($purePsScript))
$b64Renamer = [Convert]::ToBase64String($utf8Bom.GetPreamble() + $utf8Bom.GetBytes($renamerPsScript))
$b64Setup = [Convert]::ToBase64String($utf8Bom.GetPreamble() + $utf8Bom.GetBytes($setupScript))

$batContent = @"
@echo off
setlocal
set "SELF=%~f0"
set "INSTALL_DIR=%LOCALAPPDATA%\AutomaticEmojiCreator"
if not exist "%INSTALL_DIR%" mkdir "%INSTALL_DIR%"

powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "`$lines = [IO.File]::ReadAllLines(`$env:SELF); `$i1 = [Array]::IndexOf(`$lines, '::PAYLOAD_MAIN::'); `$i2 = [Array]::IndexOf(`$lines, '::PAYLOAD_RENAMER::'); `$i3 = [Array]::IndexOf(`$lines, '::PAYLOAD_SETUP::'); `$i4 = [Array]::IndexOf(`$lines, '::PAYLOAD_ICON::'); [IO.File]::WriteAllBytes((Join-Path `$env:INSTALL_DIR 'Convert-Emoji.ps1'), [Convert]::FromBase64String(`$lines[`$i1 + 1])); [IO.File]::WriteAllBytes((Join-Path `$env:INSTALL_DIR 'Batch-RenameFolder.ps1'), [Convert]::FromBase64String(`$lines[`$i2 + 1])); [IO.File]::WriteAllBytes((Join-Path `$env:INSTALL_DIR 'Setup.ps1'), [Convert]::FromBase64String(`$lines[`$i3 + 1])); if (`$i4 -ge 0 -and (`$i4 + 1) -lt `$lines.Length -and -not [string]::IsNullOrWhiteSpace(`$lines[`$i4 + 1])) { [IO.File]::WriteAllBytes((Join-Path `$env:INSTALL_DIR 'chameleon_source.png'), [Convert]::FromBase64String(`$lines[`$i4 + 1])) }"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%INSTALL_DIR%\Setup.ps1"
del "%INSTALL_DIR%\Setup.ps1" >nul 2>&1

echo.
echo Setup complete! "Automatic Emoji Creator" is ready on your Desktop.
pause
exit /b 0

::PAYLOAD_MAIN::
$b64Main
::PAYLOAD_RENAMER::
$b64Renamer
::PAYLOAD_SETUP::
$b64Setup
::PAYLOAD_ICON::
$b64IconPng
"@

$batFile = Join-Path $tempPkg "Install-AutomaticEmojiCreator.bat"
Set-Content -Path $batFile -Value $batContent -Encoding ASCII

$zipPath = Join-Path $desk "AutomaticEmojiCreator.zip"
if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
Compress-Archive -Path $batFile -DestinationPath $zipPath

if (-not $PackageOnly) {
    Start-Process cmd.exe -ArgumentList "/c `"$batFile`"" -Wait
}
Remove-Item $tempPkg -Recurse -Force

Write-Host "Done! Automatic Emoji Creator installed and packaged in AutomaticEmojiCreator.zip." -ForegroundColor Green
