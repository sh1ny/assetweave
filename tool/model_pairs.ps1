$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$references = @(Get-ChildItem 'docs/design/glb-facts/screenshots' -Filter '*.png' -File)
$built = @(Get-ChildItem 'build/model-screens' -Filter '*.png' -File)
if ($references.Count -ne 40 -or $built.Count -ne 40) { throw 'Expected 40 model screens per set.' }
$target = New-Item 'build/model-pairs' -ItemType Directory -Force
foreach ($file in $references) {
    $left = $right = $pair = $graphics = $null
    try {
        $left = [Drawing.Bitmap]::FromFile($file.FullName)
        $right = [Drawing.Bitmap]::FromFile((Resolve-Path "build/model-screens/$($file.Name)").Path)
        if (!$left.Size.Equals($right.Size)) { throw "Different sizes for $($file.Name): $($left.Size) and $($right.Size)" }
        $pair = [Drawing.Bitmap]::new(2 * $left.Width, $left.Height)
        $graphics = [Drawing.Graphics]::FromImage($pair)
        $graphics.DrawImageUnscaled($left, 0, 0)
        $graphics.DrawImageUnscaled($right, $left.Width, 0)
        $pair.Save((Join-Path $target.FullName $file.Name), [Drawing.Imaging.ImageFormat]::Png)
    } finally {
        foreach ($resource in @($graphics, $pair, $right, $left)) {
            if ($resource) { $resource.Dispose() }
        }
    }
}
