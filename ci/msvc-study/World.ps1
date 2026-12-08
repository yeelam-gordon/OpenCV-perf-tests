param([ValidateSet('world','pch')][string]$Case='world',[int]$Observation=1,
    [string]$StudySlot='', [string]$SharedSource='', [string]$SharedDownloads='')
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
$PSNativeCommandUseErrorActionPreference=$false
$repo=Split-Path (Split-Path $PSScriptRoot)
$evidence=Join-Path $repo 'world-evidence'
$root=Join-Path $env:GITHUB_WORKSPACE 'world-work'
$source=Join-Path $root 'opencv';$out=Join-Path $root 'build'
if($StudySlot){
    if($StudySlot -notmatch '^\d{2}-(world|pch)$'){throw 'Invalid paired slot'}
    $evidence=Join-Path $repo "paired-evidence\world\$StudySlot"
    $root=Join-Path $env:GITHUB_WORKSPACE "world-work-$StudySlot"
    $source=Join-Path $root 'opencv';$out=Join-Path $root 'build'
}
if($SharedSource){$source=$SharedSource}
New-Item -ItemType Directory -Force $evidence,$root | Out-Null
$env:TMP=Join-Path $root 'temp';$env:TEMP=$env:TMP
New-Item -ItemType Directory $env:TMP | Out-Null
$env:OPENCV_DOWNLOAD_PATH=Join-Path $root 'downloads'
if($SharedDownloads){$env:OPENCV_DOWNLOAD_PATH=$SharedDownloads}
$env:CMAKE_BUILD_PARALLEL_LEVEL='8'
. (Join-Path $repo 'ci\advisor-study\Harness.ps1')
$plan=Get-Content (Join-Path $PSScriptRoot 'world-plan.json') -Raw | ConvertFrom-Json
$row=[ordered]@{case=$Case;observation=$Observation;accepted=$false;status='preflight';source_commit=$plan.SourceCommit;workflow_commit=$env:GITHUB_SHA;run_id=$env:GITHUB_RUN_ID;runner_environment=$env:RUNNER_ENVIRONMENT;runner_name=$env:RUNNER_NAME;image=$env:ImageVersion;process_cpu_count=[Environment]::ProcessorCount;cpu=@(Get-CimInstance Win32_Processor | Select-Object Name,NumberOfLogicalProcessors);workload='Separate HOBL4.10 world; not pooled with modular current OpenCV';advisor_invoked=$false}
function Save {$row | ConvertTo-Json -Depth 30 | Set-Content (Join-Path $evidence 'observation.json')}
function Checked($File,$Arguments,$Name,$Timeout=3300){
    $File=(Get-Command $File -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    if(-not [IO.File]::Exists($File)){throw "Resolved executable is not a single existing file: $File"}
    $r=Invoke-Logged -File $File -Arguments $Arguments -Prefix (Join-Path $evidence $Name) -TimeoutSeconds $Timeout
    if($r.exit_code -ne 0 -or $r.timed_out){throw "$Name failed: $($r.exit_code)"}
    return $r
}
function Invoke-OwnedBatch([string]$Command,[string]$Name){
    $batch=Join-Path $root "$Name.cmd"
    @('@echo off',$Command,'exit /b %errorlevel%') | Set-Content $batch
    $runner=Join-Path $root 'run-batch.ps1'
    if(-not (Test-Path $runner)){
        @('param([string]$Batch)','& $env:ComSpec /d /c $Batch','exit $LASTEXITCODE') | Set-Content $runner
    }
    Copy-Item $batch $evidence
    return Checked pwsh.exe @('-NoLogo','-NoProfile','-NonInteractive','-File',$runner,$batch) $Name 300
}
try{
    if($env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:RUNNER_ARCH -ne 'ARM64'){throw 'Only genuine hosted ARM64 allowed'}
    $inventory=@(Get-InstalledCompilerInventory)
    $inventory | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $evidence 'installed-compilers.json')
    $selected=Select-CompatibleCompiler $inventory
    if($selected.toolset_directory -ne '14.44.35207'){throw 'Exact installed stable toolset unavailable'}
    $row.toolchain=$selected
    $vcvars=Join-Path $selected.visual_studio_instance 'VC\Auxiliary\Build\vcvarsall.bat'
    $preflightSource=Join-Path $root 'verifier-adapter.cpp'
    'int main() { return 0; }' | Set-Content $preflightSource
    $preflightExe=Join-Path $root 'verifier-adapter.exe'
    $row.verifier_adapter_compile=Invoke-OwnedBatch "call `"$vcvars`" arm64 -vcvars_ver=$($selected.toolset_directory) >nul && cl /nologo /EHsc /MD /O2 `"$preflightSource`" /Fo`"$root\verifier-adapter.obj`" /Fe`"$preflightExe`"" 'verifier-adapter-compile'
    $row.verifier_adapter_run=Checked $preflightExe @() 'verifier-adapter-run' 30
    & cmake --version | Set-Content (Join-Path $evidence 'cmake-version.txt')
    if(-not ($SharedSource -and (Test-Path (Join-Path $source '.git')))){
        $null=Checked git @('clone','--no-checkout','--filter=blob:none','https://github.com/opencv/opencv.git',$source) 'source-clone' 600
    }
    $null=Checked git @('-C',$source,'checkout','--detach',$plan.SourceCommit) 'source-checkout' 600
    if((& git -C $source rev-parse HEAD).Trim() -ne $plan.SourceCommit){throw 'Source pin mismatch'}
    $defines=@($plan.OriginalPrepArguments | Where-Object {$_ -like '-D*'})
    if($defines.Count -ne 23){throw 'Expected all 23 unchanged original -D workload flags'}
    $row.original_definitions=$defines
    $cfg=@('-S',$source,'-B',$out,'-G','Visual Studio 18 2026','-A','ARM64','-T',$selected.cmake_toolset,"-DCMAKE_GENERATOR_INSTANCE=$($selected.visual_studio_instance)")+$defines
    if($Case -eq 'pch'){$cfg+="-DCMAKE_PROJECT_opencv_world_INCLUDE=$(Join-Path $PSScriptRoot 'WorldPchStudy.cmake')"}
    if(Test-Path $out){throw 'Expected absent fresh build output'}
    $row.output_previously_absent=$true;$row.status='configuring';Save
    $row.configure=Checked cmake $cfg 'configure' 900
    Copy-Item (Join-Path $out 'CMakeCache.txt') $evidence
    $compiler=@(Get-ChildItem (Join-Path $out 'CMakeFiles') -Recurse -Filter 'CMakeCXXCompiler.cmake')
    if($compiler.Count -ne 1 -or (Get-Content $compiler[0].FullName -Raw) -notmatch 'CMAKE_CXX_COMPILER_VERSION "19\.44\.'){throw 'Unpinned configured compiler'}
    Copy-Item $compiler[0].FullName $evidence
    $pre=@(Get-ChildItem $out -Recurse -File | Where-Object { $_.Extension -in @('.obj','.pch') -and $_.FullName -notmatch '\\CMakeFiles\\(?:[^\\]+\\CompilerId[^\\]*|CMakeScratch)\\'})
    $row.prebuild_project_objects_or_pch=$pre.Count
    if($pre.Count){throw 'Build was not fresh'}
    $n=[Environment]::ProcessorCount
    $native=@('/p:MultiProcCL=true',"/p:MultiProcMaxCount=$n",'/p:EnforceProcessCountAcrossBuilds=true','/p:EnableClServerMode=true',"/bl:$(Join-Path $evidence 'native.binlog')")
    $row.native_arguments=$native;$row.status='building';Save
    $row.build=Checked cmake (@('--build',$out,'--config','Release','--parallel',"$n",'--')+$native) 'build'
    if(Select-String -Path (Join-Path $evidence 'build.stdout.txt'),(Join-Path $evidence 'build.stderr.txt') -Pattern 'D9002|C465[123]|ignoring unknown option' -Quiet){throw 'Ignored option or invalid PCH warning rejects observation'}
    $inventory=@(Get-ChildItem $out -Recurse -File | Where-Object Extension -In @('.obj','.pch','.exe','.dll','.lib'))
    $inventory | Select-Object @{n='path';e={$_.FullName.Substring($out.Length+1)}},Length | Export-Csv (Join-Path $evidence 'output-inventory.csv') -NoTypeInformation
    $scratch='(?i)\\(?:CompilerId[^\\]*|CMakeScratch|TryCompile[^\\]*)\\'
    $projectInventory=@($inventory | Where-Object FullName -NotMatch $scratch)
    $row.configure_scratch_objects=@($inventory | Where-Object {$_.Extension -eq '.obj' -and $_.FullName -match $scratch}).Count
    $row.object_count=@($projectInventory | Where-Object Extension -EQ '.obj').Count
    $binaries=@(Get-ChildItem (Join-Path $out 'bin\Release') -File | Where-Object Extension -In @('.exe','.dll'))
    $row.binary_count=$binaries.Count
    $row.pch_count=@($projectInventory | Where-Object Extension -EQ '.pch').Count
    $pchObjects=@($projectInventory | Where-Object {$_.Extension -eq '.obj' -and $_.Name -match '^cmake_pch(?:\.cxx)?\.obj$'})
    $row.pch_object_count=$pchObjects.Count
    $row.pch_object_paths=@($pchObjects | ForEach-Object {$_.FullName.Substring($out.Length+1)})
    $row.pch_paths=@($projectInventory | Where-Object Extension -EQ '.pch' | ForEach-Object {$_.FullName.Substring($out.Length+1)})
    $expected=if($Case -eq 'pch'){1016}else{1015}
    if($row.object_count -ne $expected -or $row.binary_count -ne 8){throw "Workload inventory differs from required 1015(+1 PCH) objects /8 binaries: $($row.object_count) / $($row.binary_count)"}
    if(($Case -eq 'pch' -and ($row.pch_object_count -ne 1 -or $row.pch_count -ne 1)) -or ($Case -eq 'world' -and $row.pch_object_count -ne 0)){throw 'Unexpected PCH construction inventory'}
    $originalObjects=@(Get-Content (Join-Path $PSScriptRoot 'fixtures\world-original-objects.json') -Raw | ConvertFrom-Json)
    $pchObjectFiles=@($pchObjects | ForEach-Object {$_.FullName})
    $actualObjects=@($projectInventory | Where-Object {$_.Extension -eq '.obj' -and $_.FullName -notin $pchObjectFiles} | ForEach-Object {$_.FullName.Substring($out.Length+1)})
    $objectDifference=@(Compare-Object $originalObjects $actualObjects)
    $objectDifference | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $evidence 'original-object-difference.json')
    if($objectDifference.Count){throw 'Original1015 world workload object paths differ'}
    $expectedBinaries=@('opencv_annotation.exe','opencv_interactive-calibration.exe','opencv_model_diagnostics.exe','opencv_version_win32.exe','opencv_version.exe','opencv_videoio_ffmpeg4100_64.dll','opencv_visualisation.exe','opencv_world4100.dll')
    if(@(Compare-Object $expectedBinaries @($binaries.Name)).Count){throw 'Original eight world binary names differ'}
    $row.original_1015_object_paths_identical=$true
    $row.original_eight_binary_names_identical=$true
    $tlogs=@(Get-ChildItem $out -Recurse -Filter 'CL.command*.tlog')
    foreach($f in $tlogs){
        $target=Join-Path (Join-Path $evidence 'compile-commands') $f.FullName.Substring($out.Length+1)
        New-Item -ItemType Directory -Force (Split-Path $target) | Out-Null
        Copy-Item $f.FullName $target
    }
    if($Case -eq 'pch'){
        $worldCommands=@($tlogs | Where-Object FullName -Match 'opencv_world')
        $text=($worldCommands | ForEach-Object {Get-Content $_.FullName -Raw}) -join "`n"
        if($text -notmatch '(?i)/Yc' -or $text -notmatch '(?i)/Yu' -or $text -notmatch 'cmake_pch'){throw 'Missing PCH create/use evaluated compiler commands'}
    }
    $row.install=Checked cmake (@('--build',$out,'--config','Release','--target','INSTALL','--parallel',"$n",'--')+$native[0..3]+@("/bl:$(Join-Path $evidence 'install.binlog')")) 'install' 900
    $versions=@(Get-ChildItem (Join-Path $out 'install') -Recurse -Filter 'opencv_version.exe')
    if($versions.Count -ne 1){throw 'Expected exactly one installed version executable'}
    $env:PATH="$($versions[0].DirectoryName);$env:PATH"
    $row.version=Checked $versions[0].FullName @('--verbose') 'version' 300
    $verify=Join-Path $root 'verify-opencv.exe'
    $cpp=Join-Path $PSScriptRoot 'VerifyOpenCvBuild.cpp'
    $command="call `"$vcvars`" arm64 -vcvars_ver=$($selected.toolset_directory) >nul && cl /nologo /EHsc /MD /O2 /I`"$out\install\include`" `"$cpp`" /Fo`"$root\verify.obj`" /Fe`"$verify`" /link /LIBPATH:`"$out\lib\Release`" opencv_world4100.lib"
    $row.verifier_build=Invoke-OwnedBatch $command 'verifier-build'
    $row.verifier=Checked $verify @() 'native-checks' 300
    if((Get-Content (Join-Path $evidence 'native-checks.stdout.txt') -Raw) -notmatch 'PASSED 5 native checks; OpenCV 4\.10\.0'){throw 'Native numeric/image checks did not pass'}
    if(@(& git -C $source status --porcelain).Count){throw 'Source tree changed'}
    $row.status='succeeded';$row.accepted=$true
}catch{
    $row.status='failed';$row.error=$_.ToString();$_ | Out-String | Set-Content (Join-Path $evidence 'error.txt');throw
}finally{
    Save;Write-Host ('FINAL_OBSERVATION '+($row | ConvertTo-Json -Depth 30 -Compress))
}
