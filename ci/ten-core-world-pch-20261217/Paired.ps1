# Six clean builds on one genuine hosted VM: primary ABBA, then focused FIVE/TEN.
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$PSNativeCommandUseErrorActionPreference=$false
if($env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:RUNNER_ARCH -ne 'ARM64'){throw 'Genuine hosted ARM64 required'}
$repo=Split-Path (Split-Path $PSScriptRoot)
$evidence=Join-Path $repo 'ten-core-evidence\paired'
New-Item -ItemType Directory -Force $evidence | Out-Null
$root=Join-Path $env:GITHUB_WORKSPACE 'ten-core-paired-work'
if(Test-Path $root){throw 'Fresh experiment root required'}
New-Item -ItemType Directory $root | Out-Null
$source=Join-Path $root 'opencv'
$downloads=Join-Path $root 'downloads'
New-Item -ItemType Directory $downloads | Out-Null
$env:MSVC_STUDY_VERIFY_CLEANUP='1'
. (Join-Path $repo 'ci\advisor-study\Harness.ps1')
$plan=Get-Content (Join-Path $PSScriptRoot 'plan.json') -Raw | ConvertFrom-Json
$definitions=@((Get-Content (Join-Path $repo 'ci\msvc-study\world-plan.json') -Raw | ConvertFrom-Json).OriginalPrepArguments | Where-Object {$_ -like '-D*'})
if($definitions.Count -ne 23){throw 'Fixed world performance definitions changed'}
$state=[ordered]@{
    accepted=$false;status='running';run_id=$env:GITHUB_RUN_ID;workflow_commit=$env:GITHUB_SHA
    plan=$plan;sequence=@('baseline','candidate','candidate','baseline','five','ten')
    runner_name=$env:RUNNER_NAME;runner_environment=$env:RUNNER_ENVIRONMENT;image=$env:ImageVersion
    cpu=@(Get-CimInstance Win32_Processor | Select-Object Name,NumberOfLogicalProcessors)
    process_cpu_count=[Environment]::ProcessorCount
    definitions=$definitions;observations=@();process_checks=@()
    baseline_policy='Original CI policy: --parallel 8 and default /MP; no shared budget or CLserver properties. Eight projects on a four-CPU hosted runner is deliberately the actual CI policy, not a serial baseline.'
    candidate_policy='Same workload + TEN-STL-and-public-core native world PCH + --parallel N, MultiProcCL, MultiProcMaxCount=N, EnforceProcessCountAcrossBuilds and EnableClServerMode. No RM/cgthreads.'
    incremental_policy='Slots5/6: fresh FIVE versus TEN, identical public core, shared-N/CLserver and workload. Only five STL includes differ. n1/arm, exploratory, never added to the combined percentage.'
    cache_policy='Only pinned source, download cache and OS/file caches persist. Six initially absent build/temp/install roots; no restored objects/PCH/compiler cache. Source pinned per slot. Time includes PCH creation, excludes configure/install/native checks. Per-slot temp roots isolate outputs; no TMP optimization policy is compared.'
}
function Save {$state | ConvertTo-Json -Depth 40 | Set-Content (Join-Path $evidence 'paired.json')}
function Checked($File,$Arguments,$Name,$Destination=$evidence,$Timeout=3300){
    $exe=(Get-Command $File -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    $r=Invoke-Logged -File $exe -Arguments $Arguments -Prefix (Join-Path $Destination $Name) -TimeoutSeconds $Timeout
    if($r.exit_code -ne 0 -or $r.timed_out){throw "$Name failed: $($r.exit_code)"}
    return $r
}
function Assert-NoServers($Phase){
    $remaining=@(Get-CimInstance Win32_Process | Where-Object Name -Match '^(?:MSBuild|MSBuildTaskHost|ClServer|cl|link|mspdbsrv|Tracker|VCTIP)\.exe$' | Select-Object ProcessId,ParentProcessId,Name,CommandLine)
    $state.process_checks+=@{phase=$Phase;remaining=$remaining}
    Save
    if($remaining.Count){throw "Compiler/build-server survived between builds: $Phase"}
}
try{
    Assert-NoServers 'before-first'
    $inventory=@(Get-InstalledCompilerInventory)
    $inventory | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $evidence 'installed-compilers.json')
    $tool=Select-CompatibleCompiler $inventory
    if($tool.toolset_directory -ne '14.44.35207'){throw 'Exact installed stable v143 required'}
    $state.toolchain=$tool
    $vcvars=Join-Path $tool.visual_studio_instance 'VC\Auxiliary\Build\vcvarsall.bat'
    $null=Checked git @('clone','--filter=blob:none','--no-checkout',$plan.product_repository,$source) 'clone' $evidence 600
    $n=[Environment]::ProcessorCount
    $baselineObjects=$null;$baselineBinaries=$null;$baselineExports=$null
    for($i=0;$i -lt $state.sequence.Count;$i++){
        $case=$state.sequence[$i]
        $slot='{0:D2}-{1}' -f ($i+1),$case
        $dest=Join-Path $evidence $slot
        $work=Join-Path $root $slot
        $out=Join-Path $work 'build'
        if(Test-Path $work){throw 'Output was not initially absent'}
        New-Item -ItemType Directory $dest,$work | Out-Null
        $env:TMP=Join-Path $work 'temp';$env:TEMP=$env:TMP
        New-Item -ItemType Directory $env:TMP | Out-Null
        $env:OPENCV_DOWNLOAD_PATH=$downloads
        $sha=if($case -eq 'baseline'){$plan.baseline_commit}elseif($case -eq 'five'){$plan.five_commit}else{$plan.candidate_commit}
        $null=Checked git @('-C',$source,'checkout','--detach',$sha) 'checkout' $dest 600
        if((& git -C $source rev-parse HEAD).Trim() -ne $sha){throw 'Source pin mismatch'}
        $cfg=@('-S',$source,'-B',$out,'-G','Visual Studio 18 2026','-A','ARM64','-T',$tool.cmake_toolset,"-DCMAKE_GENERATOR_INSTANCE=$($tool.visual_studio_instance)")+$definitions
        if($case -ne 'baseline'){$cfg+=@('-DENABLE_PRECOMPILED_HEADERS=ON','-DENABLE_WORLD_PRECOMPILED_HEADERS=ON','-DOPENCV_WORLD_PCH_INCLUDE_CORE=ON')}else{$cfg+=@('-DENABLE_WORLD_PRECOMPILED_HEADERS=OFF','-DOPENCV_WORLD_PCH_INCLUDE_CORE=OFF')}
        $row=[ordered]@{slot=$slot;case=$case;source_commit=$sha;accepted=$false;output_previously_absent=$true}
        $row.configure=Checked cmake $cfg 'configure' $dest 900
        Copy-Item (Join-Path $out 'CMakeCache.txt') $dest
        $compiler=@(Get-ChildItem (Join-Path $out 'CMakeFiles') -Recurse -Filter CMakeCXXCompiler.cmake)
        if($compiler.Count -ne 1 -or (Get-Content $compiler[0].FullName -Raw) -notmatch 'CMAKE_CXX_COMPILER_VERSION "19\.44\.'){throw 'Configured compiler pin mismatch'}
        Copy-Item $compiler[0].FullName $dest
        $worldProject=Join-Path $out 'modules\world\opencv_world.vcxproj'
        Copy-Item $worldProject $dest
        [xml]$projectXml=Get-Content $worldProject -Raw
        if($case -eq 'baseline'){
            $mp=@($projectXml.SelectNodes("//*[local-name()='ItemDefinitionGroup']/*[local-name()='ClCompile']/*[local-name()='MultiProcessorCompilation']") | Where-Object InnerText -EQ 'true')
            if(-not $mp.Count){throw 'Generated baseline project did not preserve default multiprocess compilation'}
        }
        $scratch='(?i)\\(?:CompilerId[^\\]*|CMakeScratch|TryCompile[^\\]*)\\'
        $pre=@(Get-ChildItem $out -Recurse -File | Where-Object {$_.Extension -in @('.obj','.pch','.gch') -and $_.FullName -notmatch $scratch})
        if($pre.Count){throw 'Preexisting project object/PCH'}
        $jobs=if($case -eq 'baseline'){8}else{$n}
        $env:CMAKE_BUILD_PARALLEL_LEVEL="$jobs"
        $native=if($case -eq 'baseline'){@()}else{@('/p:MultiProcCL=true',"/p:MultiProcMaxCount=$n",'/p:EnforceProcessCountAcrossBuilds=true','/p:EnableClServerMode=true')}
        $row.project_parallelism=$jobs
        $row.native_build_properties=@($native)
        $row.build=Checked cmake (@('--build',$out,'--config','Release','--parallel',"$jobs",'--','/v:normal')+$native+@("/bl:$(Join-Path $dest 'build.binlog')")) 'build' $dest
        if(Select-String -Path (Join-Path $dest 'build.stdout.txt'),(Join-Path $dest 'build.stderr.txt') -Pattern 'D9002|C465[123]|ignoring unknown option' -Quiet){throw 'Ignored option or invalid PCH warning'}
        $files=@(Get-ChildItem $out -Recurse -File | Where-Object {$_.Extension -in @('.obj','.pch','.gch','.exe','.dll','.lib','.a') -and $_.FullName -notmatch $scratch})
        $files | Select-Object @{n='path';e={$_.FullName.Substring($out.Length+1)}},Length | Export-Csv (Join-Path $dest 'output-inventory.csv') -NoTypeInformation
        # 5.x's GNU ASM initialization also sets CMAKE_PCH_EXTENSION=.gch.
        # The retained native MSVC /Fp command in run49687259479 proves this
        # is the actual world PCH path, not a missing or unused artifact.
        $pch=@($files | Where-Object Extension -In @('.pch','.gch'))
        $pchObjects=@($files | Where-Object {$_.Extension -eq '.obj' -and $_.Name -match '^cmake_pch(?:\.cxx)?\.obj$'})
        $pchObjectPaths=@($pchObjects | ForEach-Object {$_.FullName})
        $objects=@($files | Where-Object {$_.Extension -eq '.obj' -and $_.FullName -notin $pchObjectPaths} | ForEach-Object {$_.FullName.Substring($out.Length+1)} | Sort-Object)
        $binaries=@(Get-ChildItem (Join-Path $out 'bin\Release') -File | Where-Object Extension -In @('.exe','.dll') | Select-Object -ExpandProperty Name | Sort-Object)
        if($i -eq 0){$baselineObjects=$objects;$baselineBinaries=$binaries}
        if(@(Compare-Object $baselineObjects $objects).Count -or @(Compare-Object $baselineBinaries $binaries).Count){throw 'Current-source original object paths or binary names changed'}
        $expected=if($case -ne 'baseline'){1}else{0}
        if($pch.Count -ne $expected -or $pchObjects.Count -ne $expected){throw "Expected exactly $expected PCH and PCH builder objects; found $($pch.Count) and $($pchObjects.Count)"}
        $row.original_objects=$objects.Count;$row.binary_names=$binaries;$row.pch_count=$pch.Count
        $row.pch_paths=@($pch | ForEach-Object {$_.FullName.Substring($out.Length+1)})
        $row.identical_original_object_paths=$true;$row.identical_binary_names=$true
        $tlogs=@(Get-ChildItem $out -Recurse -Filter 'CL.command*.tlog')
        foreach($f in $tlogs){
            $target=Join-Path (Join-Path $dest 'compile-commands') $f.FullName.Substring($out.Length+1)
            New-Item -ItemType Directory -Force (Split-Path $target) | Out-Null
            Copy-Item $f.FullName $target
        }
        $text=(@($tlogs | Where-Object FullName -Match 'opencv_world' | ForEach-Object {Get-Content $_.FullName -Raw})) -join "`n"
        if($case -ne 'baseline' -and ($text -notmatch '(?i)/Yc' -or $text -notmatch '(?i)/Yu')){throw 'Missing evaluated PCH create/use commands'}
        if($case -eq 'baseline' -and $text -match '(?i)/Y[cu]'){throw 'Baseline unexpectedly used PCH'}
        # MSBuild deliberately omits /MP from incremental command tlogs. Check
        # the generated project AND actual native command output, not a tlog
        # assumption. Both timed arms use the same normal verbosity.
        $buildText=Get-Content (Join-Path $dest 'build.stdout.txt') -Raw
        if($text -notmatch '(?i)(?:^|\s)/O2(?:\s|$)' -or $text -match '(?i)(?:^|\s)/Od(?:\s|$)'){throw 'Default native Release optimization flags not retained'}
        $row.native_default_optimization_retained=$true
        if($case -eq 'baseline' -and $buildText -notmatch '(?i)(?:^|\s)/MP(?:\d+)?(?:\s|$)'){throw 'CI baseline actual default /MP command not evidenced'}
        if($case -ne 'baseline'){
            $headers=@(Get-ChildItem (Join-Path $out 'modules\world') -Recurse -Filter cmake_pch.hxx)
            if(-not $headers.Count){throw 'Missing generated PCH wrapper'}
            foreach($header in $headers){
                $wrapper=Get-Content $header.FullName -Raw
                if(([regex]::Matches($wrapper,'stl_pch\.hpp')).Count -ne 1 -or
                   ([regex]::Matches($wrapper,'opencv2[/\\]core\.hpp')).Count -ne 1 -or
                   $wrapper -match 'precomp\.hpp'){throw 'Expected exactly one STL wrapper and one public core include'}
            }
            $stl=Get-Content (Join-Path $source 'modules\world\src\stl_pch.hpp') -Raw
            $includes=@([regex]::Matches($stl,'(?m)^#include <([^>]+)>') | ForEach-Object {$_.Groups[1].Value})
            $expectedIncludes=if($case -eq 'five'){'algorithm,cmath,memory,string,vector'}else{'algorithm,cmath,functional,limits,memory,mutex,ostream,string,utility,vector'}
            if(($includes -join ',') -cne $expectedIncludes){throw "Exact STL header profile differs: $case"}
            Copy-Item $headers[0].FullName (Join-Path $dest 'cmake_pch.hxx')
            Copy-Item (Join-Path $source 'modules\world\src\stl_pch.hpp') (Join-Path $dest 'stl_pch.hpp')
            $row.stl_headers=$includes
            $row.exact_stl_and_core_headers=$true
        }
        $row.install=Checked cmake (@('--build',$out,'--config','Release','--target','INSTALL','--parallel',"$n",'--')+$native+@("/bl:$(Join-Path $dest 'install.binlog')")) 'install' $dest 900
        $versions=@(Get-ChildItem (Join-Path $out 'install') -Recurse -Filter opencv_version.exe)
        if($versions.Count -ne 1){throw 'Exactly one installed version executable required'}
        $env:PATH="$($versions[0].DirectoryName);$env:PATH"
        $row.version=Checked $versions[0].FullName @('--verbose') 'version' $dest 120
        # Current 5.x may inherit GNU-style library names from ASM detection
        # despite native MSVC C/C++. Discover the actual import library rather
        # than changing the workload's toolchain/feature definitions.
        $libs=@(Get-ChildItem (Join-Path $out 'lib\Release') -File |
            Where-Object Name -Match '^(?:lib)?opencv_world[0-9]+\.(?:lib|dll\.a)$')
        if($libs.Count -ne 1){throw 'Expected one world import library'}
        $batch=Join-Path $work 'consumer.cmd'
        # This consumer uses OpenCV 5's initializer-list API (the 4.10
        # Mat_ comma initializer was removed). It already passed the separate
        # integrated native regression job at this exact product candidate.
        $cpp=Join-Path $PSScriptRoot 'regression-consumer.cpp'
        $verify=Join-Path $work 'verify.exe'
        $worldDll=@(Get-ChildItem (Join-Path $out 'bin\Release') -File |
            Where-Object Name -Match '^(?:lib)?opencv_world[0-9]+\.dll$')
        if($worldDll.Count -ne 1){throw 'Expected one world DLL'}
        @('@echo off',"call `"$vcvars`" arm64 -vcvars_ver=$($tool.toolset_directory) >nul && cl /nologo /std:c++17 /EHsc /MD /O2 /I`"$out\install\include`" `"$cpp`" /Fo`"$work\verify.obj`" /Fe`"$verify`" /link `"$($libs[0].FullName)`"",'exit /b %errorlevel%') | Set-Content $batch
        $row.consumer_build=Checked $env:ComSpec @('/d','/c',$batch) 'consumer-build' $dest 300
        $row.native_checks=Checked $verify @() 'native-checks' $dest 120
        if((Get-Content (Join-Path $dest 'native-checks.stdout.txt') -Raw) -notmatch 'PASSED 5 installed-package checks; OpenCV 5\.'){throw 'Native checks did not pass'}
        $exportsBatch=Join-Path $work 'exports.cmd'
        @('@echo off',"call `"$vcvars`" arm64 -vcvars_ver=$($tool.toolset_directory) >nul && dumpbin /nologo /exports `"$($worldDll[0].FullName)`"",'exit /b %errorlevel%') | Set-Content $exportsBatch
        $null=Checked $env:ComSpec @('/d','/c',$exportsBatch) 'exports' $dest 120
        $exports=@(foreach($line in Get-Content (Join-Path $dest 'exports.stdout.txt')){
            if($line -match '^\s+\d+\s+[0-9A-F]+\s+[0-9A-F]+\s+(.+)$'){$Matches[1]}
        }) | Sort-Object
        if(-not $exports.Count){throw 'Missing exported symbols'}
        if($i -eq 0){$baselineExports=$exports}
        if(@(Compare-Object $baselineExports $exports).Count){throw 'World DLL exported symbol names changed'}
        $row.identical_exported_symbols=$true;$row.exported_symbol_count=$exports.Count
        if(@(& git -C $source status --porcelain).Count){throw 'Pinned source modified'}
        $row.accepted=$true
        $state.observations+=@($row)
        Save
        Assert-NoServers "after-$slot"
    }
    $a=@($state.observations | Where-Object case -EQ baseline | ForEach-Object {$_.build.seconds} | Sort-Object)
    $b=@($state.observations | Where-Object case -EQ candidate | ForEach-Object {$_.build.seconds} | Sort-Object)
    $state.control_median_seconds=($a[0]+$a[1])/2
    $state.candidate_median_seconds=($b[0]+$b[1])/2
    $state.saving_percent=100*(1-$state.candidate_median_seconds/$state.control_median_seconds)
    $five=@($state.observations | Where-Object case -EQ five)[0].build.seconds
    $ten=@($state.observations | Where-Object case -EQ ten)[0].build.seconds
    $state.incremental_five_seconds=$five
    $state.incremental_ten_seconds=$ten
    $state.incremental_saving_percent=100*(1-$ten/$five)
    $state.incremental_n_per_arm=1
    $state.accepted=$true;$state.status='completed'
}catch{
    $state.status='failed';$state.error=$_.ToString();throw
}finally{
    Save
    Write-Host ('DELIVERY_RESULT '+($state | ConvertTo-Json -Depth 40 -Compress))
}
