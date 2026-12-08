param([ValidateSet('A','B','C','D','E')][string]$Case='A',[int]$Observation=1,
    [string]$StudySlot='', [string]$SharedSource='', [string]$SharedDownloads='', [switch]$SkipFixtures)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$PSNativeCommandUseErrorActionPreference=$false
$repo=Split-Path (Split-Path $PSScriptRoot)
$evidence=Join-Path $repo 'msvc-evidence'
$root=Join-Path $env:GITHUB_WORKSPACE 'msvc-work'
$source=Join-Path $root 'opencv'
$out=Join-Path $root 'build'
if($StudySlot){
    if($StudySlot -notmatch '^\d{2}-[AB]$'){throw 'Invalid paired slot'}
    $evidence=Join-Path $repo "paired-evidence\modular\$StudySlot"
    $root=Join-Path $env:GITHUB_WORKSPACE "msvc-work-$StudySlot"
    $source=Join-Path $root 'opencv';$out=Join-Path $root 'build'
}
if($SharedSource){$source=$SharedSource}
New-Item -ItemType Directory -Force $evidence,$root | Out-Null
$env:TMP=Join-Path $root 'temp'; $env:TEMP=$env:TMP
New-Item -ItemType Directory $env:TMP | Out-Null
$env:OPENCV_DOWNLOAD_PATH=Join-Path $root 'downloads'
if($SharedDownloads){$env:OPENCV_DOWNLOAD_PATH=$SharedDownloads}
$env:OPENCV_FOR_THREADS_NUM='8'
$env:OPENCV_TEST_REQUIRE_DATA='0'; $env:OPENCV_TEST_CHECK_OPTIONAL_DATA='0'
$env:OPENCV_OPENCL_RUNTIME='disabled'
$env:CMAKE_BUILD_PARALLEL_LEVEL='8'
. (Join-Path $repo 'ci\advisor-study\Harness.ps1')
. (Join-Path $PSScriptRoot 'CompileProof.ps1')
$row=[ordered]@{
    case=$Case; observation=$Observation; status='preflight'; accepted=$false
    workflow_commit=$env:GITHUB_SHA; run_id=$env:GITHUB_RUN_ID
    source_commit='db0380a7a0f76c4bd44fd1a21ebca5c1b072b402'
    pr359_head='f41c110ae6c49fc162593c423ead99fbab97a49f'
    runner_name=$env:RUNNER_NAME; runner_environment=$env:RUNNER_ENVIRONMENT
    image=$env:ImageVersion; process_cpu_count=[Environment]::ProcessorCount
    cpu=@(Get-CimInstance Win32_Processor | Select-Object Name,NumberOfLogicalProcessors)
    os=Get-CimInstance Win32_OperatingSystem | Select-Object Caption,Version,TotalVisibleMemorySize
    advisor_invoked=$false; temp=$env:TMP; lifecycle='Private owned Job Object closes descendants after each command, same as retained accepted harness. No /nr:false.'
}
function Save { $row | ConvertTo-Json -Depth 30 | Set-Content (Join-Path $evidence 'observation.json') }
function Checked($File,$Arguments,$Name,$Timeout=3300) {
    $File=(Get-Command $File -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    if(-not [IO.File]::Exists($File)){throw "Resolved executable is not a single existing file: $File"}
    $r=Invoke-Logged -File $File -Arguments $Arguments -Prefix (Join-Path $evidence $Name) -TimeoutSeconds $Timeout
    if($r.exit_code -ne 0 -or $r.timed_out){ throw "$Name failed: $($r.exit_code)" }
    return $r
}
function Assert-NoIgnored($Prefix) {
    if(Select-String -Path "$Prefix.stdout.txt","$Prefix.stderr.txt" -Pattern 'D9002|ignoring unknown option' -Quiet){throw "Compiler ignored a switch: $Prefix"}
}
try {
    if($env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:RUNNER_ARCH -ne 'ARM64'){throw 'Only genuine GitHub-hosted ARM64 runners are permitted.'}
    $inventory=@(Get-InstalledCompilerInventory)
    $inventory | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $evidence 'installed-compilers.json')
    $selected=Select-CompatibleCompiler $inventory
    if($selected.toolset_directory -ne '14.44.35207'){throw 'Exact previously accepted toolset 14.44.35207 unavailable; no native workload is permitted.'}
    $row.toolchain=$selected
    & cmake --version | Set-Content (Join-Path $evidence 'cmake-version.txt')
    $common=@('-G','Visual Studio 18 2026','-A','ARM64','-T',$selected.cmake_toolset,"-DCMAKE_GENERATOR_INSTANCE=$($selected.visual_studio_instance)")
    $hook=Join-Path $PSScriptRoot 'ProjectTemp.targets'
    $n=[Environment]::ProcessorCount
    if($n -lt 1){$n=[int]$env:CMAKE_BUILD_PARALLEL_LEVEL}
    $native=@('/p:MultiProcCL=true',"/p:MultiProcMaxCount=$n",'/p:EnforceProcessCountAcrossBuilds=true','/p:EnableClServerMode=true',"/p:ForceImportBeforeCppTargets=$hook")
    $row.shared_native_arguments=$native
    if(-not $SkipFixtures){
    Test-CompileProofScope (Join-Path $root 'collector-regression') $evidence
    $fixture=Join-Path $root 'fixture'
    New-Item -ItemType Directory $fixture | Out-Null
    @'
cmake_minimum_required(VERSION 3.20)
project(FlagFixture C CXX)
add_library(fixture STATIC one.c two.cpp)
'@ | Set-Content (Join-Path $fixture 'CMakeLists.txt')
    'int one(void) { return 1; }' | Set-Content (Join-Path $fixture 'one.c')
    'int two() { return 2; }' | Set-Content (Join-Path $fixture 'two.cpp')
    # Validate both compiler options and real TMP target execution before any full build.
    foreach($cg in 1,2){
        $fb=Join-Path $root "fixture-$cg"
        $null=Checked cmake (@('-S',$fixture,'-B',$fb)+$common) "fixture-$cg-configure" 300
        $null=Checked cmake (@('--build',$fb,'--config','Release','--parallel',"$n",'--')+$native+@("/p:StudyBackendThreads=$cg",'/p:StudyProjectTemp=true',"/bl:$(Join-Path $evidence "fixture-$cg.binlog")")) "fixture-$cg-build" 300
        Assert-NoIgnored (Join-Path $evidence "fixture-$cg-build")
        $null=Export-CompileProof $fb (Join-Path $evidence "fixture-$cg-commands") "/cgthreads$cg"
        $proof=@(Get-ChildItem $fb -Recurse -Filter 'study-tmp-proof.txt')
        if($proof.Count -ne 1){throw 'Per-project TMP fixture hook did not execute exactly once.'}
        $text=Get-Content $proof[0].FullName -Raw
        if($text -notmatch 'set=.*study-tmp' -or $text -notmatch 'restored=' -or $text -notmatch 'original='){throw 'Incomplete TMP set/restore proof.'}
        Copy-Item $proof[0].FullName (Join-Path $evidence "fixture-$cg-tmp-proof.txt")
    }
    $row.preflight='passed C/CXX cgthreads1 and cgthreads2 actual-command and no-D9002 checks; TMP SetEnv/restoration fixture passed'
    }else{
        if(-not $StudySlot){throw 'Fixture omission allowed only for explicit same-VM paired validation'}
        $row.preflight='existing validated collector; no additional backend/TMP fixture experiment'
    }
    Save
    if(-not ($SharedSource -and (Test-Path (Join-Path $source '.git')))){
        $null=Checked git @('clone','--no-checkout','--filter=blob:none','https://github.com/opencv/opencv.git',$source) 'source-clone' 600
    }
    $null=Checked git @('-C',$source,'checkout','--detach',$row.source_commit) 'source-checkout' 600
    $head=(& git -C $source rev-parse HEAD).Trim()
    if($head -ne $row.source_commit){throw 'Source pin mismatch'}
    $row.source_clean_before=@(& git -C $source status --porcelain)
    if($row.source_clean_before.Count){throw 'Source edits are forbidden'}
    if(Test-Path $out){throw 'Build output must be fresh'}
    $row.output_previously_absent=$true
    $cfg=@('-S',$source,'-B',$out,'-DCL_Z_OPTION=/Z7','-DBUILD_EXAMPLES=ON','-DOPENCV_ENABLE_NONFREE=ON','-DCMAKE_BUILD_TYPE=Release','-DWITH_OPENCL=OFF')+$common
    $flag=''
    if($Case -in @('C','D')){
        $flag=if($Case -eq 'C'){'/cgthreads1'}else{'/cgthreads2'}
    }
    $row.status='configuring'; Save
    $row.configure=Checked cmake $cfg 'configure' 900
    Copy-Item (Join-Path $out 'CMakeCache.txt') $evidence
    $baselineFlags=Get-Content (Join-Path $PSScriptRoot 'fixtures\baseline-cmake-flags.json') -Raw | ConvertFrom-Json
    foreach($property in $baselineFlags.PSObject.Properties){
        $line=@(Get-Content (Join-Path $out 'CMakeCache.txt') | Where-Object {$_ -like "$($property.Name):STRING=*"})
        if($line.Count -ne 1 -or $line[0].Split('=',2)[1] -ne $property.Value){throw "Baseline compiler defaults changed: $($property.Name)"}
    }
    foreach($lang in @('C','CXX')){
        $compiler=@(Get-ChildItem (Join-Path $out 'CMakeFiles') -Recurse -Filter "CMake${lang}Compiler.cmake")
        if($compiler.Count -ne 1){throw 'Ambiguous compiler'}
        $text=Get-Content $compiler[0].FullName -Raw
        Copy-Item $compiler[0].FullName $evidence
        if($text -notmatch "CMAKE_${lang}_COMPILER_VERSION `"19\.44\."){throw 'Unpinned configured compiler'}
    }
    $objects=@(Get-ChildItem $out -Recurse -Filter '*.obj' | Where-Object FullName -NotMatch '\\CMakeFiles\\(?:[^\\]+\\CompilerId[^\\]*|CMakeScratch)\\')
    $row.prebuild_project_objects=$objects.Count
    if($objects.Count){throw 'Project objects existed before native build'}
    $argsNative=@($native)
    if($Case -eq 'B'){$argsNative+='/p:UseMSBuildResourceManager=true'}
    if($Case -eq 'E'){$argsNative+='/p:StudyProjectTemp=true'}
    if($Case -eq 'C'){$argsNative+='/p:StudyBackendThreads=1'}
    if($Case -eq 'D'){$argsNative+='/p:StudyBackendThreads=2'}
    $argsNative+="/bl:$(Join-Path $evidence 'native.binlog')"
    $row.native_arguments=$argsNative
    $row.status='building'; Save
    $row.build=Checked cmake (@('--build',$out,'--config','Release','--parallel',"$n",'--')+$argsNative) 'build' 3300
    Assert-NoIgnored (Join-Path $evidence 'build')
    $row.compile_proof=Export-CompileProof $out (Join-Path $evidence 'compile-commands') $flag
    $propertyProof=@(Get-ChildItem $out -Recurse -Filter '*.study-properties.txt')
    if($propertyProof.Count -lt 20){throw 'Missing build-time property application evidence'}
    foreach($p in $propertyProof){
        $target=Join-Path (Join-Path $evidence 'evaluated-properties') $p.FullName.Substring($out.Length+1)
        New-Item -ItemType Directory -Force (Split-Path $target) | Out-Null
        Copy-Item $p.FullName $target
    }
    $tmpProof=@(Get-ChildItem $out -Recurse -Filter 'study-tmp-proof.txt')
    $row.tmp_applied_projects=$tmpProof.Count
    if($Case -eq 'E' -and $tmpProof.Count -lt 20){throw 'Per-project TMP was not broadly applied'}
    if($Case -ne 'E' -and $tmpProof.Count){throw 'Control TMP hook was not a no-op'}
    foreach($p in $tmpProof){
        $target=Join-Path (Join-Path $evidence 'tmp-proof') $p.FullName.Substring($out.Length+1)
        New-Item -ItemType Directory -Force (Split-Path $target) | Out-Null
        Copy-Item $p.FullName $target
    }
    $inventory=@(Get-ChildItem $out -Recurse -File | Where-Object Extension -In @('.obj','.pch','.exe','.dll','.lib'))
    $inventory | Select-Object @{n='path';e={$_.FullName.Substring($out.Length+1)}},Length | Export-Csv (Join-Path $evidence 'output-inventory.csv') -NoTypeInformation
    $row.object_count=@($inventory | Where-Object Extension -EQ '.obj').Count
    $row.pch_count=@($inventory | Where-Object Extension -EQ '.pch').Count
    $row.binary_count=@($inventory | Where-Object Extension -In @('.exe','.dll')).Count
    if($row.object_count -lt 2000 -or $row.binary_count -lt 200){throw 'Native build no-op or incomplete workload'}
    $bin=Join-Path $out 'bin\Release'; $env:PATH="$bin;$env:PATH"
    $row.version=Checked (Join-Path $bin 'opencv_version.exe') @('--verbose') 'version' 300
    $row.smoke=@()
    foreach($t in @(@{name='core';filter='Core_Mat.*:Core_Matx.*';expected=18},@{name='imgproc';filter='Imgproc_Hist_Calc.*:Imgproc_Hist_Compare.*';expected=7})){
        $xml=Join-Path $evidence "$($t.name).xml"
        $r=Checked (Join-Path $bin "opencv_test_$($t.name).exe") @("--gtest_filter=$($t.filter)",'--test_threads=8',"--gtest_output=xml:$xml") $t.name 300
        [xml]$doc=Get-Content $xml -Raw
        $passed=@($doc.SelectNodes('//testcase[not(failure) and not(skipped) and not(@status="notrun")]')).Count
        if($passed -ne $t.expected -or [int]$doc.testsuites.failures -ne 0){throw 'Smoke count mismatch'}
        $row.smoke+=@{name=$t.name;passed=$passed;result=$r}
    }
    $row.source_clean_after=@(& git -C $source status --porcelain)
    if($row.source_clean_after.Count){throw 'Source tree changed'}
    $row.status='succeeded';$row.accepted=$true
} catch {
    $row.status='failed';$row.error=$_.ToString()
    $_ | Out-String | Set-Content (Join-Path $evidence 'error.txt')
    throw
} finally {
    Save
    Write-Host ('FINAL_OBSERVATION '+($row | ConvertTo-Json -Depth 30 -Compress))
}
