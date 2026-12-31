$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$viewer = @(Get-ChildItem 'docs/design/model-viewer/screenshots' -Filter '*.png' -File)
$facts = @(Get-ChildItem 'docs/design/glb-facts/screenshots' -Filter '*.png' -File |
    Where-Object Name -Match '^(dark|light)-(asset|project|grid|grid-states|compact-1024-grid-states)\.png$')
$built = @(Get-ChildItem 'build/model-screens' -Filter '*.png' -File)
$references = @{}
foreach ($file in $viewer + $facts) { $references.Add($file.Name, $file) }
# These amendments have words but no separate approved bitmap. Compare the
# closest approved card layout and label it rather than invent a reference.
foreach ($theme in 'dark', 'light') {
    foreach ($card in 'display-limit', 'unsupported', 'busy', 'no-bone-count') {
        $base = if ($card -eq 'no-bone-count') { 'no-geometry' } else { 'viewer-failed' }
        $references.Add("$theme-$card.png", $references["$theme-$base.png"])
    }
}
if ($viewer.Count -ne 66 -or $facts.Count -ne 10 -or $built.Count -ne $references.Count) { throw 'Expected 66 approved viewer, 10 retained facts and 8 amended screens.' }
$target = New-Item 'build/model-pairs' -ItemType Directory -Force
foreach ($file in $built) {
    $left = $right = $pair = $graphics = $null
    try {
        $planned = $references[$file.Name]
        if (!$planned) { throw "No reference for $($file.Name)" }
        $left = [Drawing.Bitmap]::FromFile($planned.FullName)
        $right = [Drawing.Bitmap]::FromFile($file.FullName)
        if (!$left.Size.Equals($right.Size)) { throw "Different sizes for $($file.Name): $($left.Size) and $($right.Size)" }
        $pair = [Drawing.Bitmap]::new(2 * $left.Width, ($left.Height + 28))
        $graphics = [Drawing.Graphics]::FromImage($pair)
        $graphics.Clear([Drawing.Color]::Black)
        $label = if ($planned.Name -eq $file.Name) { 'Approved' } else { 'Layout only, amended words' }
        $graphics.DrawString("$label - $($planned.Name)", [Drawing.SystemFonts]::MessageBoxFont, [Drawing.Brushes]::White, 8, 5)
        $graphics.DrawString("Built widgets, test surface (not GPU evidence) - $($file.Name)", [Drawing.SystemFonts]::MessageBoxFont, [Drawing.Brushes]::White, ($left.Width + 8), 5)
        $graphics.DrawImageUnscaled($left, 0, 28)
        $graphics.DrawImageUnscaled($right, $left.Width, 28)
        $pair.Save((Join-Path $target.FullName $file.Name), [Drawing.Imaging.ImageFormat]::Png)
    } finally {
        foreach ($resource in @($graphics, $pair, $right, $left)) {
            if ($resource) { $resource.Dispose() }
        }
    }
}
