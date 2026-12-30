$ErrorActionPreference='Stop'
. "$PSScriptRoot/../measure.ps1"
$rows=foreach($i in 0..49){
    [pscustomobject]@{round=1+[math]::Floor($i/5);phase='closed';privateBytes=if($i -lt 25){100}else{100+64MB};
        dedicated=if($i -lt 25){100}else{101+64MB};shared=if($i -eq 27){1GB}else{0}}
}
$stats=Measure-Growth $rows
if(!$stats[0].pass -or $stats[1].pass -or !$stats[2].pass -or $stats[2].peak -ne 1GB){throw 'Wrong memory result'}
$rows[14].shared=$null
try{Measure-Growth $rows;throw 'Accepted missing GPU counter'}catch{if($_ -notlike '*Missing sample*'){throw}}
$frames=0..299 | ForEach-Object {$_*33000L}
if(!(Measure-Orbit $frames).pass -or (Measure-Orbit $frames[1..299]).pass){throw 'Wrong frame minimum'}
$frames[299]+=168000
if((Measure-Orbit $frames).pass){throw 'Accepted a stall'}
if((Measure-Orbit (0..299 | ForEach-Object {$_*51000L})).pass){throw 'Accepted slow frames'}
