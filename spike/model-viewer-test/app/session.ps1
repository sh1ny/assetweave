#requires -Version 7.4
param([Parameter(Mandatory)][string]$Models,[Parameter(Mandatory)][string]$Out,
      [string]$AI,[string]$Blender,[switch]$DryRun)
$ErrorActionPreference='Stop'
. "$PSScriptRoot/measure.ps1"
$exe = Join-Path $PSScriptRoot 'viewer_test.exe'
$Out = [IO.Path]::GetFullPath($Out,$PWD.Path)
if(Test-Path -LiteralPath $Out){ throw 'Choose a new private output folder.' }
$good = [ordered]@{}
$order = if($DryRun){'Fox','RobotExpressive'}else{'static','prop-4k','Fox','RobotExpressive','Acropora'}
foreach($name in $order){ $good[$name]=(Get-Item -LiteralPath (Join-Path $Models "$name.glb")).FullName }
if($AI -and !$DryRun){$good.AI=(Get-Item -LiteralPath $AI).FullName}
if(!$DryRun){Write-Host 'Expect 45 to 50 minutes. Allow 60 minutes for the session.'}
Write-Host 'Checking the files and installed software. Press Ctrl+C to stop at any time.'
foreach($item in 'viewer_test.exe','flutter_windows.dll','WebView2Loader.dll','data/icudtl.dat','data/app.so',
    'data/flutter_assets/studio.exr','viewer.html','reference.py','compare.html','msvcp140.dll','vcruntime140.dll'){
    if(!(Test-Path -LiteralPath (Join-Path $PSScriptRoot $item) -PathType Leaf)){throw "Missing $item. Extract the whole ZIP."}
}
foreach($file in $good.Values){
    $stream=[IO.File]::OpenRead($file)
    try{
        $reader=[IO.BinaryReader]::new($stream)
        if($reader.ReadUInt32() -ne 0x46546c67 -or $reader.ReadUInt32() -ne 2 -or $reader.ReadUInt32() -ne $stream.Length){throw "Not a complete GLB: $file"}
        $length=$reader.ReadUInt32()
        if($reader.ReadUInt32() -ne 0x4e4f534a){throw "Missing GLB JSON: $file"}
        $doc=[Text.Encoding]::UTF8.GetString($reader.ReadBytes($length)) | ConvertFrom-Json -AsHashtable -Depth 100
        foreach($part in @($doc.images)+@($doc.buffers)){
            if($part.uri -and $part.uri -notlike 'data:*'){throw "Use a self-contained GLB: $file"}
        }
        if($doc.accessors.count -eq 0 -or ($doc.accessors | Where-Object { $_.count -ge [int]::MaxValue })){throw "Check accessor counts in $file"}
    }finally{$stream.Dispose()}
}
$runtime = Get-ItemProperty 'HKLM:/SOFTWARE/WOW6432Node/Microsoft/EdgeUpdate/Clients/*','HKCU:/SOFTWARE/Microsoft/EdgeUpdate/Clients/*','HKLM:/SOFTWARE/Microsoft/EdgeUpdate/Clients/*' -ErrorAction SilentlyContinue |
    Where-Object { $_.name -like '*WebView2*' } | Select-Object -First 1 -ExpandProperty pv
if(!$DryRun){
    if(!$runtime){throw 'Install the WebView2 Evergreen runtime first.'}
    if(!$Blender){
        $Blender=(Get-Command blender.exe).Source
        $shim=[IO.Path]::ChangeExtension($Blender,'.shim')
        if((Test-Path $shim) -and (Get-Content $shim -Raw) -match 'path = "([^"]+)"'){$Blender=$Matches[1]}
    }
    $bin=Get-Item -LiteralPath $Blender
    $v=$bin.VersionInfo
    $blenderVersion="$($v.ProductMajorPart).$($v.ProductMinorPart).$($v.ProductBuildPart)"
    if($blenderVersion -ne '5.3.1'){throw 'Pass -Blender with the path to Blender 5.3.1.'}
    $Blender=$bin.FullName
    Get-CimClass Win32_PerfFormattedData_GPUPerformanceCounters_GPUProcessMemory | Out-Null
    Get-CimClass Win32_PerfFormattedData_PerfProc_Process | Out-Null
}
[IO.Directory]::CreateDirectory($Out) | Out-Null
$log="$Out/session.log"
function Note($text){$line="$(Get-Date -Format o) $text";Write-Host $line;Add-Content -LiteralPath $log -Value $line}
function Save($file,$value){[IO.File]::WriteAllText($file,(ConvertTo-Json -Depth 20 -Compress -InputObject $value))}
Get-FileHash -LiteralPath (@($good.Values)+@($exe,"$PSScriptRoot/data/flutter_assets/studio.exr")) | Export-Csv "$Out/hashes.csv"
Save "$Out/system.json" @{
    windows=[Environment]::OSVersion.VersionString;webview=$runtime;gpu=@(Get-CimInstance Win32_VideoController | Select-Object Name,DriverVersion)
    blender=$blenderVersion;flutter='3.50.3';dart='3.14.3';flutter_scene='0.25.1';three='0.188.0';sdk='1.0.4443.33'
}

# Keep the entire process tree in a private job. Closing its last handle also
# stops WebView2 children if the host crashes or the owner interrupts the run.
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
public static class ViewerJob {
 [DllImport("kernel32.dll")] static extern SafeFileHandle CreateJobObject(IntPtr attr, string name);
 [DllImport("kernel32.dll")] static extern bool SetInformationJobObject(SafeFileHandle h, int kind, byte[] data, int length);
 [DllImport("kernel32.dll")] static extern bool AssignProcessToJobObject(SafeFileHandle h, IntPtr process);
 [DllImport("kernel32.dll")] static extern bool QueryInformationJobObject(SafeFileHandle h, int kind, [Out] byte[] data, int length, IntPtr returned);
 public static bool KillsOnClose(SafeFileHandle h) {
   var data=new byte[144];
   return QueryInformationJobObject(h,9,data,data.Length,IntPtr.Zero) && (BitConverter.ToUInt32(data,16) & 0x2000)!=0;
 }
 public static SafeFileHandle Own(IntPtr process) {
   var h=CreateJobObject(IntPtr.Zero,null);
   var data=new byte[144]; data[17]=32;
   if(!SetInformationJobObject(h,9,data,data.Length) || !AssignProcessToJobObject(h,process)){
     h.Dispose();throw new Exception("Cannot isolate the viewer process tree");
   }
   return h;
 }
}
'@
function Test-Answers([string]$line,[int]$expected){
    if(!$line -or !(Test-Json -Json $line -ErrorAction SilentlyContinue)){return $false}
    $values=ConvertFrom-Json -InputObject $line -AsHashtable -NoEnumerate
    return $values -is [Collections.IDictionary] -and $values.psbase.Count -eq $expected
}
if($DryRun){
    $example=[ordered]@{}
    foreach($i in 1..70){$example["Viewer comparison question $i"]='Yes'}
    $line=ConvertTo-Json -InputObject $example -Compress
    if(!(Test-Answers $line 70) -or (Test-Answers $line.Substring(0,1022) 70) -or (Test-Answers $line 71)){
        throw 'Answer validation failed'
    }
    Note 'Accepted 70 answers and rejected truncated and wrong-count lines.'
}
function Run($program,$argv,$dir,[scriptblock]$body){
    $info=[Diagnostics.ProcessStartInfo]::new($program)
    $info.WorkingDirectory=$dir;$info.UseShellExecute=$false;$info.CreateNoWindow=$true
    $info.RedirectStandardError=$true;$info.RedirectStandardOutput=$true
    $info.Environment['TEMP']=$dir;$info.Environment['TMP']=$dir
    $info.Environment['BLENDER_USER_CONFIG']="$dir/config";$info.Environment['BLENDER_USER_CACHE']="$dir/cache"
    foreach($arg in $argv){$info.ArgumentList.Add($arg)}
    $proc=[Diagnostics.Process]::new();$proc.StartInfo=$info
    $job=$null;$stdout=$null;$stderr=$null
    try{
        if(!$proc.Start()){throw 'Could not start the process'}
        $job=[ViewerJob]::Own($proc.Handle)
        if($DryRun){
            if(![ViewerJob]::KillsOnClose($job)){throw 'Missing kill-on-close flag'}
            Note 'Windows confirmed the kill-on-close flag.'
        }
        $stdout=$proc.StandardOutput.ReadToEndAsync();$stderr=$proc.StandardError.ReadToEndAsync()
        & $body
        if(!$proc.HasExited -and $proc.CloseMainWindow()){ $null=$proc.WaitForExit(5000) }
    }finally{
        if($job){$job.Dispose()}
        if($proc.Id){
            if(!$job -and !$proc.HasExited){$proc.Kill($true)}
            $proc.WaitForExit()
            if($stdout){[IO.File]::WriteAllText("$dir/stdout.log",$stdout.GetAwaiter().GetResult())}
            if($stderr){[IO.File]::WriteAllText("$dir/stderr.log",$stderr.GetAwaiter().GetResult())}
            $proc.Dispose()
        }
    }
}
function Receive-Result([int]$limit=180000){
    $timer=[Diagnostics.Stopwatch]::StartNew()
    while(![IO.File]::Exists("$dir/reply.json")){
        if($proc.HasExited){throw "Process exited with code $($proc.ExitCode)"}
        if($timer.ElapsedMilliseconds -gt $limit){throw 'Timed out waiting for the viewer'}
        Start-Sleep -Milliseconds 25
    }
    $reply=Get-Content -LiteralPath "$dir/reply.json" -Raw | ConvertFrom-Json -AsHashtable
    [IO.File]::Delete("$dir/reply.json")
    return $reply
}
function Request($q,[switch]$Bad,[string]$Shot){
    Save "$dir/request.tmp" $q
    [IO.File]::Move("$dir/request.tmp","$dir/request.json")
    $a=if($Bad){Receive-Result 5000}else{Receive-Result}
    if($a.png){
        [IO.File]::WriteAllBytes("$dir/$Shot.png",[Convert]::FromBase64String($a.png))
        $a.Remove('png')
    }
    if($a.frames){
        $a.frames | ForEach-Object {[pscustomobject]@{microseconds=$_}} | Export-Csv "$dir/orbit.csv"
        $a=if($DryRun){@{timingsRecorded=$a.frames.Count}}else{Measure-Orbit $a.frames}
    }
    Note "$($q.op) $Shot $(ConvertTo-Json -Compress -InputObject $a)"
    if(!$Bad -and $a.error){throw $a.error}
    return $a
}
function Open-Model($name){
    Note "Loading $name"
    [IO.File]::WriteAllText("$dir/selected.txt",$good[$name])
    $a=Request @{op='open';frame=$frames[$name].frame}
    if(!$a.loaded){throw 'No complete picture'}
    $state.loaded=$true
    return $a
}
function Close-Model {
    if(!(Request @{op='close'}).closed){throw 'No close acknowledgement'}
    $state.closed=$true
}
function Read-Sample($round,$name,$phase){
    $tree=@(Get-CimInstance Win32_Process -Property ProcessId,ParentProcessId)
    $ids=@($proc.Id)
    do{
        $children=@($tree | Where-Object { $_.ParentProcessId -in $ids -and $_.ProcessId -notin $ids } | ForEach-Object ProcessId)
        $ids+=$children
    }while($children.Count)
    $cpu=@(Get-CimInstance Win32_PerfFormattedData_PerfProc_Process | Where-Object IDProcess -in $ids)
    $gpu=@(Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUProcessMemory | Where-Object { $_.Name -match '^pid_(\d+)_' -and [int]$Matches[1] -in $ids })
    $row=[pscustomobject]@{time=Get-Date -Format o;round=$round;model=$name;phase=$phase;pids=$ids -join ':';privateBytes=$null;dedicated=$null;shared=$null}
    if($cpu.Count -eq $ids.Count){$row.privateBytes=($cpu | Measure-Object PrivateBytes -Sum).Sum}
    if($gpu.Count){
        $row.dedicated=($gpu | Measure-Object DedicatedUsage -Sum).Sum
        $row.shared=($gpu | Measure-Object SharedUsage -Sum).Sum
    }
    $row
}
function Sample($round,$name,$phase){
    try{$row=Read-Sample $round $name $phase}
    catch [Microsoft.Management.Infrastructure.CimException]{$row=$null}
    if($null -in @($row.privateBytes,$row.dedicated,$row.shared)){
        Note "Repeating the incomplete $phase counter sample for $name in round $round."
        $row=Read-Sample $round $name $phase
    }
    $row | Export-Csv "$dir/memory.csv" -Append
    $row
}
function Ask-Owner($question){
    do{$answer=Read-Host "Click the viewer window first. Then come back here and type yes or no. $question [yes/no]"}until($answer -in 'yes','no')
    Note "$question $answer"
}
function Motion($name,$model){
    if($name -eq 'Fox'){
        if(!$model.duration){throw 'Walk missing'}
        $a=Request @{op='stride'} -Shot Fox-pause
        Start-Sleep -Seconds 2
        $b=Request @{op='shot';angle=0} -Shot Fox-paused
        $same=(Get-FileHash "$dir/Fox-pause.png").Hash -eq (Get-FileHash "$dir/Fox-paused.png").Hash
        Note "Pause held pose and clock: $($same -and $a.clock -eq $b.clock)"
        foreach($pct in 25,75){
            $pose=Request @{op='shot';angle=0;seek=$pct/100} -Shot "Fox-$pct"
            $duration=if($DryRun){$model.duration}else{$frames.Fox.walkSeconds}
            Note "Seek within one frame: $([math]::Abs($pose.clock-$duration*$pct/100) -le 1/30)"
        }
    }elseif($name -eq 'RobotExpressive'){
        foreach($label in 'rest','angry','return'){
            $null=Request @{op='shot';angle=0;frame=$frames.RobotExpressive.face;weight=[int]($label -eq 'angry')} -Shot "RobotExpressive-$label"
        }
    }
}
function Exercise {
    $a=Receive-Result
    Note "Startup: $($a | ConvertTo-Json -Compress)"
    if(!$a.started){throw $a.error}
    $state.started=$true
    foreach($name in $good.Keys){
        $model=Open-Model $name
        # The stride and both pause captures must use the same front camera.
        $null=Request @{op='shot';angle=[math]::PI/4} -Shot "$name-side"
        $null=Request @{op='shot';angle=0} -Shot "$name-front"
        if($name -eq 'Acropora' -or ($DryRun -and $name -eq 'RobotExpressive')){
            Note 'The model will turn for ten seconds. Leave the window visible.'
            Start-Sleep -Seconds 2
            $null=Request @{op='orbit'}
            if(!$DryRun){
                $null=Request @{op='manual'}
                Ask-Owner 'Drag the scan. Does it follow smoothly? R resets the view.'
            }
        }
        if($name -eq 'Fox' -and !$DryRun){
            $null=Request @{op='manual'}
            Ask-Owner 'Press P to play Walk and S to pause. Do the joints bend without detached skin? Keys 1 and 3 seek. Press R to reset.'
            Close-Model;$model=Open-Model $name
        }
        Motion $name $model
        if($name -eq 'RobotExpressive' -and !$DryRun){
            $null=Request @{op='manual'}
            Ask-Owner 'Press M twice. Does the face change and return?'
        }
        Close-Model
    }
    if($renderer -eq 'three.js'){
        $p=Request @{op='probes'}
        Note "Denied HTTPS, WebSocket and navigation: $(('https' -in $p.denials) -and ('wss' -in $p.denials) -and (Test-Path -LiteralPath "$dir/navigation.denied"))"
    }
    if(!$DryRun){
        Note 'Measuring memory. Please leave the window visible for ten rounds.'
        $samples=foreach($round in 1..10){
            foreach($name in $order){
                $null=Open-Model $name
                Sample $round $name loaded
                Close-Model
                Start-Sleep -Seconds 2
                Sample $round $name closed
            }
        }
        try{Note "Memory: $(Measure-Growth $samples | ConvertTo-Json -Compress)"}catch{Note "Invalid memory test: $_"}
    }
    $prop=if($DryRun){'Fox'}else{'static'}
    foreach($file in New-BadFiles $good[$prop] $dir){
        [IO.File]::WriteAllText("$dir/selected.txt",$file)
        $timer=[Diagnostics.Stopwatch]::StartNew()
        $bad=Request @{op='open';frame=$frames[$prop].frame} -Bad
        Note "$(Split-Path $file -Leaf) rejected within five seconds: $($bad.error -and $timer.ElapsedMilliseconds -le 5000)"
        $null=Open-Model $prop
        Close-Model
    }
}
$frames=@{}
if(!$DryRun){
    Note 'Blender is making the reference pictures in the background. Wait for the first viewer.'
    $ref=[IO.Directory]::CreateDirectory("$Out/Blender").FullName
    Save "$ref/models.json" $good
    Run $Blender @('-b','--factory-startup','--disable-autoexec','--python-exit-code','1','--python',"$PSScriptRoot/reference.py") $ref {
        while(!$proc.WaitForExit(250)){}
        if($proc.ExitCode){throw 'Blender could not make the references. See Blender/stderr.log and stdout.log.'}
    }
    $frames=Get-Content -LiteralPath "$ref/frames.json" -Raw | ConvertFrom-Json -AsHashtable
}
if(!$DryRun){Note 'Put PowerShell beside the viewer so you can see both windows.'}
foreach($renderer in 'flutter_scene','three.js'){
    $state=[ordered]@{started=$false;loaded=$false;closed=$false}
    $folder=[IO.Directory]::CreateDirectory("$Out/$renderer").FullName
    $arguments=if($renderer -eq 'three.js'){'--web'}
    Note "Starting $renderer. Escape closes its window."
    try{Run $exe $arguments $folder {Exercise}}
    catch{Note "$renderer stopped: $_ $($_.ScriptStackTrace)"}
    finally{Note "$renderer $(ConvertTo-Json -Compress -InputObject $state)"}
}
if($DryRun){return}
$groups=[Collections.Generic.List[object]]::new()
foreach($name in $good.Keys){
    foreach($view in 'front','side'){
        $groups.Add(@("$name-$view",@('Are all parts and the outline intact?','Do map placement and colour match?','Can you tell the finishes apart, including glass where present?')))
    }
}
foreach($view in 'Fox-25','Fox-75','RobotExpressive-rest','RobotExpressive-angry','RobotExpressive-return'){
    $groups.Add(@($view,@('Does the pose or expression match Blender?')))
}
$html=[IO.File]::ReadAllText("$PSScriptRoot/compare.html").Replace('/*GROUPS*/[]',(ConvertTo-Json -Compress -Depth 5 -InputObject $groups))
[IO.File]::WriteAllText("$Out/compare.html",$html)
Note "Open $Out/compare.html locally. Compare the pictures and click Prepare answers. Keep all results private."
$expected=0
foreach($group in $groups){$expected+=2*$group[1].Count}
do{
    $null=Read-Host 'Copy the selected answer line, then press Enter here without pasting'
    $answers=Get-Clipboard -Raw
    $valid=Test-Answers $answers $expected
    if(!$valid){Write-Host "The clipboard does not contain $expected answers. Click Prepare answers and copy the whole line again."}
}until($valid)
[IO.File]::WriteAllText("$Out/answers.json",$answers)
Note "Done. The pictures, answers, logs and measurements are in $Out. Do not upload this folder."
