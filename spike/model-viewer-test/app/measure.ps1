function Measure-Orbit([long[]]$Frames) {
    if ($Frames.Count -lt 2) { throw 'No usable frame timings' }
    $gaps = for ($i=1; $i -lt $Frames.Count; $i++) {
        $gap = ($Frames[$i] - $Frames[$i-1]) / 1000
        if ($gap -le 0) { throw 'Repeated or out-of-order frame' }
        $gap
    }
    $sorted = @($gaps | Sort-Object)
    $p95 = $sorted[[math]::Ceiling($sorted.Count * .95)-1]
    [pscustomobject]@{frames=$Frames.Count; p95Ms=$p95; maxMs=$sorted[-1];
        pass=($Frames.Count -ge 300 -and $p95 -le 50 -and $sorted[-1] -le 200)}
}

function Measure-Growth($Samples) {
    $closed = @($Samples | Where-Object phase -eq closed)
    if ($closed.Count -ne 50) { throw 'Expected 50 post-close samples' }
    foreach ($counter in 'privateBytes','dedicated','shared') {
        $values = for ($i=0; $i -lt 50; $i++) {
            $row = $closed[$i]
            if ($row.round -ne 1+[math]::Floor($i/5) -or $null -eq $row.$counter) {
                throw "Missing sample for $counter"
            }
            $row.$counter
        }
        $early = ($values[0..24] | Measure-Object -Minimum).Minimum
        $late = ($values[25..49] | Measure-Object -Minimum).Minimum
        [pscustomobject]@{counter=$counter;early=$early;late=$late;growth=$late-$early;
            peak=($Samples | Measure-Object $counter -Maximum).Maximum;pass=($late-$early -le 64MB)}
    }
}

function New-BadFiles($Source,$Folder) {
    $bytes = [IO.File]::ReadAllBytes($Source)
    $n = [BitConverter]::ToInt32($bytes,12)
    $json = [Text.Encoding]::UTF8.GetString($bytes,20,$n)
    foreach ($case in 'half','header','bin','count','texture') {
        $copy = $bytes.Clone()
        switch ($case) {
            half { [array]::Resize([ref]$copy,[int]($bytes.Length/2)) }
            header { [BitConverter]::GetBytes([int]($bytes.Length+40)).CopyTo($copy,8) }
            bin { [BitConverter]::GetBytes([int]($bytes.Length+40)).CopyTo($copy,20+$n) }
            default {
                $doc = ConvertFrom-Json -AsHashtable -InputObject $json -Depth 100
                if ($case -eq 'count') { $doc.accessors[0].count = [int]::MaxValue }
                else { $doc.images[0] = @{uri='missing.png'} }
                $body = [Text.Encoding]::UTF8.GetBytes(($doc | ConvertTo-Json -Compress -Depth 100))
                $size = [int](4*[math]::Ceiling($body.Length/4))
                $copy = [byte[]]::new($bytes.Length+$size-$n)
                [array]::Copy($bytes,$copy,20)
                [BitConverter]::GetBytes($copy.Length).CopyTo($copy,8)
                [BitConverter]::GetBytes($size).CopyTo($copy,12)
                $body.CopyTo($copy,20)
                for($p=$body.Length;$p -lt $size;$p++){ $copy[20+$p]=32 }
                [array]::Copy($bytes,20+$n,$copy,20+$size,$bytes.Length-20-$n)
            }
        }
        $path = Join-Path $Folder "$case.glb"
        [IO.File]::WriteAllBytes($path,$copy)
        $path
    }
}
