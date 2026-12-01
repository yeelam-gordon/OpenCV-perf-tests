#requires -Version 7.2
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$PSNativeCommandUseErrorActionPreference = $false
$repo = Split-Path (Split-Path $PSScriptRoot)
$evidence = Join-Path $repo 'advisor-evidence'
$root = Join-Path $env:GITHUB_WORKSPACE 'advisor-work'
$source = Join-Path $root 'opencv'
New-Item -ItemType Directory -Path $evidence, $root -Force | Out-Null
$env:TEMP = Join-Path $root 'temp'
$env:TMP = $env:TEMP
New-Item -ItemType Directory -Path $env:TEMP -Force | Out-Null
if ($env:TEMP -match '\s') { throw 'A space-free process-scoped TEMP/TMP is required.' }
$env:OPENCV_DOWNLOAD_PATH = Join-Path $root 'downloads'
$env:OPENCV_FOR_THREADS_NUM = '8'
$env:OPENCV_TEST_REQUIRE_DATA = '0'
$env:OPENCV_TEST_CHECK_OPTIONAL_DATA = '0'
$env:OPENCV_OPENCL_RUNTIME = 'disabled'
. (Join-Path $PSScriptRoot 'Harness.ps1')
$selectedToolchain = Get-Content (Join-Path $repo 'advisor-preflight\selected-toolchain.json') -Raw | ConvertFrom-Json
if ($selectedToolchain.compiler_file_version -notmatch '^19\.44\.' -or $selectedToolchain.machine -ne 'ARM64') {
    throw 'Preflight did not evidence an installed native ARM64 MSVC 19.44 toolchain.'
}
$toolchainArguments = @('-T', $selectedToolchain.cmake_toolset,
    "-DCMAKE_GENERATOR_INSTANCE=$($selectedToolchain.visual_studio_instance)")

$order = @('ci','advisor','server','threaded','combined','combined','threaded','server','advisor','ci')
$study = [ordered]@{
    status = 'running'
    opencv_commit = 'db0380a7a0f76c4bd44fd1a21ebca5c1b072b402'
    defaults_commit = '26e5e9767c2278b18eec51763a1a85de7a44cfc3'
    predeclared_order = $order
    architecture = 'ARM64'
    runner_label = 'windows-11-arm'
    runner_name = $env:RUNNER_NAME
    image_os = $env:ImageOS
    image_version = $env:ImageVersion
    run_id = $env:GITHUB_RUN_ID
    workflow_commit = $env:GITHUB_SHA
    toolchain = $selectedToolchain
    baseline_gate = 'pending; first CI-default build and smoke must pass before other observations'
    baseline_advisor_policy = 'Resolver is never invoked for CI-default observations; AdvisorSeconds is zero.'
    temp = $env:TEMP
    cpu = @(Get-CimInstance Win32_Processor | Select-Object Name, NumberOfCores, NumberOfLogicalProcessors)
    process_cpu_count = [Environment]::ProcessorCount
    os = Get-CimInstance Win32_OperatingSystem | Select-Object Caption, Version, TotalVisibleMemorySize
    observations = @()
    limitations = @(
        'Full main OpenCV defaults; no contrib, opencv_extra testdata, external model downloads, or production Python/dependency provisioning.',
        'Hosted installed optional dependencies and Python discovery may differ; per-observation CMakeCache and configure logs are authoritative.',
        'Fresh output directory per observation; no compiler-cache restore; shared source/download cache; not OS page-cache cold.',
        'Configure and advisor evaluation are excluded from build clock. Sequential counterbalanced screen: two observations per supported case.',
        'No pooled comparison with the separate local ARM64 machine. No broad NoReg claim.'
    )
}
function Save-Study {
    $study | ConvertTo-Json -Depth 30 | Set-Content (Join-Path $evidence 'study.json')
    if ($study.observations.Count -gt 0) {
        Write-Host ('OBSERVATION ' + ($study.observations[-1] | ConvertTo-Json -Depth 30 -Compress))
    }
}
Write-Host ('STUDY_METADATA ' + ($study | ConvertTo-Json -Depth 10 -Compress))
Save-Study
try {
    $cmake = (Get-Command cmake.exe).Source
    $cmakeVersion = & $cmake --version
    $cmakeVersion | Set-Content (Join-Path $evidence 'cmake-version.txt')
    Write-Host ($cmakeVersion -join "`n")
    & $cmake --help | Set-Content (Join-Path $evidence 'cmake-help.txt')
    & pwsh --version | Set-Content (Join-Path $evidence 'powershell-version.txt')
    $probeSource = Join-Path $root 'engine-probe-source'
    $probeBuild = Join-Path $root 'engine-probe-build'
    New-Item -ItemType Directory -Path $probeSource | Out-Null
    "cmake_minimum_required(VERSION 3.20)`nproject(EngineProbe NONE)" | Set-Content (Join-Path $probeSource 'CMakeLists.txt')
    $probeArguments = @('-S',$probeSource,'-B',$probeBuild,'-G','Visual Studio 18 2026','-A','ARM64') + $toolchainArguments
    $probe = Invoke-Logged -File $cmake -Arguments $probeArguments -Prefix (Join-Path $evidence 'engine-probe-configure') -TimeoutSeconds 300
    if ($probe.exit_code -ne 0) { throw 'Installed hosted generator probe failed.' }
    $probe = Invoke-Logged -File $cmake -Arguments @('--build',$probeBuild,'--config','Release','--target','ZERO_CHECK','--verbose') -Prefix (Join-Path $evidence 'engine-probe-build') -TimeoutSeconds 300
    if ($probe.exit_code -ne 0) { throw 'CMake-selected MSBuild capability probe failed.' }
    $probeLog = Get-Content (Join-Path $evidence 'engine-probe-build.stdout.txt') -Raw
    $commandLine = @($probeLog -split "`r?`n" | Where-Object { $_ -match 'Run Build Command\(s\):' })
    if ($commandLine.Count -ne 1 -or $commandLine[0] -notmatch '(?i)([A-Za-z]:[\\/][^"\r\n]*?MSBuild\.exe)') { throw 'Could not identify exact CMake-selected MSBuild from verbose probe.' }
    $msbuild = $Matches[1].Replace('/', '\')
    $probeInstance = @(Get-Content (Join-Path $probeBuild 'CMakeCache.txt') | Where-Object { $_ -match '^CMAKE_GENERATOR_INSTANCE:' })
    $study.msbuild_selection = @{path=$msbuild; method='Separate minimal ZERO_CHECK verbose probe, matching fresh generator instance'}
    Save-Study
    $checkout = Invoke-Logged -File (Get-Command git.exe).Source -Arguments @('clone','--no-checkout','--filter=blob:none','https://github.com/opencv/opencv.git',$source) -Prefix (Join-Path $evidence 'source-clone') -TimeoutSeconds 600
    if ($checkout.exit_code -ne 0) { throw 'Source clone failed.' }
    & git -C $source checkout --detach $study.opencv_commit
    if ($LASTEXITCODE -ne 0) { throw 'Pinned source checkout failed.' }
    & git -C $source rev-parse HEAD | Set-Content (Join-Path $evidence 'source-commit.txt')
    $counts = @{}
    foreach ($case in $order) {
        if (-not $counts.ContainsKey($case)) { $counts[$case] = 0 }
        $counts[$case]++
        $id = '{0:D2}-{1}-{2}' -f ($study.observations.Count + 1), $case, $counts[$case]
        $out = Join-Path $root $id
        $logs = Join-Path $evidence $id
        New-Item -ItemType Directory -Path $logs | Out-Null
        if (Test-Path $out) { throw "Output directory already exists: $out" }
        $row = [ordered]@{ id = $id; case = $case; output_previously_absent = $true; status = 'configuring' }
        $observationTimer = [Diagnostics.Stopwatch]::StartNew()
        $study.observations += $row
        Save-Study
        $env:CMAKE_BUILD_PARALLEL_LEVEL = $null
        $configureArgs = @('-S',$source,'-B',$out,'-G','Visual Studio 18 2026','-A','ARM64',
            '-DCL_Z_OPTION=/Z7','-DBUILD_EXAMPLES=ON','-DOPENCV_ENABLE_NONFREE=ON',
            '-DCMAKE_BUILD_TYPE=Release','-DWITH_OPENCL=OFF') + $toolchainArguments
        $row.configure = Invoke-Logged -File $cmake -Arguments $configureArgs -Prefix (Join-Path $logs 'configure') -TimeoutSeconds 600
        $row.ConfigureSeconds = $row.configure.seconds
        if ($row.configure.exit_code -ne 0) {
            $row.status = 'configure_failed'
            Save-Study
            if ($study.observations.Count -eq 1) { Add-BaselineGateSkips $study; break }
            continue
        }
        Copy-Item (Join-Path $out 'CMakeCache.txt') $logs
        $cache = Get-Content (Join-Path $out 'CMakeCache.txt')
        $instance = @($cache | Where-Object { $_ -match '^CMAKE_GENERATOR_INSTANCE:' })
        if ($instance.Count -ne 1 -or $probeInstance.Count -ne 1 -or $instance[0] -ne $probeInstance[0]) { throw 'Fresh generator instance differs from selected-engine probe.' }
        $row.msbuild_path = $msbuild
        $msbuildVersion = & $msbuild -version
        $msbuildVersion | Set-Content (Join-Path $logs 'msbuild-version.txt')
        Write-Host ('MSBUILD_VERSION ' + ($msbuildVersion -join ' '))
        $help = @(& $msbuild -help 2>&1) -join "`n"
        $help | Set-Content (Join-Path $logs 'msbuild-help.txt')
        $supportsMt = $help -match '(?im)(?:^|\s)[/-](?:mt|multithreaded)(?=[\s:\[,]|$)'
        $row.mt_advertised = $supportsMt
        $compilerFiles = @(Get-ChildItem (Join-Path $out 'CMakeFiles') -Recurse -Filter CMakeCXXCompiler.cmake -File)
        if ($compilerFiles.Count -ne 1) { throw 'Generated C++ compiler information was not unambiguous.' }
        foreach ($compilerFile in $compilerFiles) {
            Copy-Item $compilerFile.FullName (Join-Path $logs $compilerFile.Name)
            $compilerText = Get-Content $compilerFile.FullName -Raw
            $compilerText -split "`r?`n" | Where-Object { $_ -match '^set\((?:CMAKE_CXX_COMPILER(?:_ID|_VERSION)?|MSVC_CXX_ARCHITECTURE_ID) ' } |
                ForEach-Object { Write-Host ('COMPILER_OBSERVED ' + $_) }
            $observedPath = [regex]::Match($compilerText, '(?m)^set\(CMAKE_CXX_COMPILER "([^"]+)"\)').Groups[1].Value.Replace('/', '\')
            $observedVersion = [regex]::Match($compilerText, '(?m)^set\(CMAKE_CXX_COMPILER_VERSION "([^"]+)"\)').Groups[1].Value
            if ($observedPath -ine $selectedToolchain.compiler_path -or $observedVersion -notmatch '^19\.44\.') {
                throw "CMake did not select the evidenced pinned 19.44 compiler: $observedPath / $observedVersion"
            }
            $row.compiler_path = $observedPath
            $row.compiler_version = $observedVersion
        }
        $row.AdvisorSeconds = 0.0
        $row.advisor_invoked = $false
        if ($case -ne 'ci') {
            $advisorTimer = [Diagnostics.Stopwatch]::StartNew()
            $row.advisor_invoked = $true
            try {
                $resolved = & {
                    param($Resolver, $Project, $Engine)
                    $plan = . $Resolver -Path $Project -Configuration Release -Platform ARM64 -MSBuildPath $Engine
                    [pscustomobject]@{ Plan = $plan; Analysis = $report }
                } (Join-Path $PSScriptRoot 'tool\Resolve-CppBuildParameters.ps1') (Join-Path $out 'ALL_BUILD.vcxproj') $msbuild
            } finally {
                $advisorTimer.Stop()
                $row.AdvisorSeconds = $advisorTimer.Elapsed.TotalSeconds
                Write-Host ("ADVISOR_SECONDS $id $($row.AdvisorSeconds)")
            }
            $plan = $resolved.Plan
            $resolved.Analysis | ConvertTo-Json -Depth 30 | Set-Content (Join-Path $logs 'analysis.json')
            $plan | ConvertTo-Json -Depth 30 | Set-Content (Join-Path $logs 'plan.json')
            $row.plan = $plan
            $row.graph = $resolved.Analysis | Select-Object ProjectInstances, DeclaredProjectGraphWidth,
                DependencyDepthInProjects, ActiveTranslationUnits, TranslationUnitOverlapUpperBound, AvailableProcessorReference
        }
        $objects = @(Get-ChildItem $out -Recurse -Filter *.obj -File)
        $probeObjects = @($objects | Where-Object { $_.FullName -match '\\CMakeFiles\\(?:[^\\]+\\CompilerId[^\\]*|CMakeScratch)\\' })
        $projectObjects = @($objects | Where-Object { $_ -notin $probeObjects })
        $row.prebuild_probe_objects = @($probeObjects.FullName)
        $row.prebuild_project_object_count = $projectObjects.Count
        if ($projectObjects.Count -ne 0) { throw "Project objects existed before build: $id" }
        if ($case -in @('threaded','combined') -and -not $supportsMt) {
            $row.status = 'unsupported'
            $row.reason = 'CMake-selected installed MSBuild help does not advertise /mt; engine not replaced.'
            Save-Study
            Remove-Item $out -Recurse -Force
            continue
        }
        $buildArgs = @('--build',$out,'--config','Release')
        $native = @()
        if ($case -eq 'ci') {
            $env:CMAKE_BUILD_PARALLEL_LEVEL = '8'
        } else {
            $native = @($plan.Parameters)
            if ($case -in @('server','combined')) { $native += '/p:EnableClServerMode=true' }
            if ($case -in @('threaded','combined')) { $native += '/mt' }
            $buildArgs += @('--') + $native
        }
        $row.parallel_level_environment = $env:CMAKE_BUILD_PARALLEL_LEVEL
        $row.native_arguments = $native
        $row.status = 'building'
        Save-Study
        $row.build = Invoke-Logged -File $cmake -Arguments $buildArgs -Prefix (Join-Path $logs 'build')
        $observationTimer.Stop()
        $row.BuildSeconds = $row.build.seconds
        $row.EndToEndSeconds = $observationTimer.Elapsed.TotalSeconds
        $row.ConfigureAdvisorBuildSeconds = $row.ConfigureSeconds + $row.AdvisorSeconds + $row.BuildSeconds
        $row.ProductionStageSeconds = $row.ConfigureSeconds + $row.BuildSeconds
        if ($case -ne 'ci') { $row.ProductionStageSeconds += $row.AdvisorSeconds }
        $inventory = @(Get-ChildItem $out -Recurse -File | Where-Object Extension -In @('.obj','.pch','.exe','.dll','.lib'))
        $inventory | Select-Object @{n='path';e={$_.FullName.Substring($out.Length + 1)}}, Length |
            Export-Csv (Join-Path $logs 'output-inventory.csv') -NoTypeInformation
        $row.object_count = @($inventory | Where-Object Extension -EQ '.obj').Count
        $row.output_file_count = $inventory.Count
        $row.status = if ($row.build.exit_code -eq 0) { 'build_succeeded' } else { 'build_failed' }
        if ($row.build.exit_code -eq 0) {
            $bin = Join-Path $out 'bin\Release'
            $env:PATH = "$bin;$env:PATH"
            $row.smoke = @()
            $row.smoke += Invoke-Logged -File (Join-Path $bin 'opencv_version.exe') -Arguments @('--verbose') -Prefix (Join-Path $logs 'version') -TimeoutSeconds 300
            foreach ($test in @(
                @{name='core';filter='Core_Mat.*:Core_Matx.*'},
                @{name='imgproc';filter='Imgproc_Hist_Calc.*:Imgproc_Hist_Compare.*'}
            )) {
                $xml = Join-Path $logs "$($test.name).xml"
                $result = Invoke-Logged -File (Join-Path $bin "opencv_test_$($test.name).exe") `
                    -Arguments @("--gtest_filter=$($test.filter)",'--test_threads=8',"--gtest_output=xml:$xml") `
                    -Prefix (Join-Path $logs $test.name) -TimeoutSeconds 300
                $tests = 0
                $failures = -1
                if (Test-Path $xml) {
                    [xml]$doc = Get-Content $xml -Raw
                    $tests = [int]$doc.testsuites.tests
                    $failures = [int]$doc.testsuites.failures
                }
                $result | Add-Member tests $tests
                $result | Add-Member failures $failures
                $passedTests = if (Test-Path $xml) { @($doc.SelectNodes('//testcase[not(failure) and not(skipped) and not(@status="notrun")]')).Count } else { 0 }
                $result | Add-Member passed_tests $passedTests
                $result | Add-Member passed ($passedTests -gt 0 -and $failures -eq 0 -and $result.exit_code -eq 0)
                $row.smoke += $result
            }
            $row.status = if (@($row.smoke | Where-Object { $_.exit_code -ne 0 -or ($_.PSObject.Properties.Name -contains 'passed' -and -not $_.passed) }).Count -eq 0) { 'succeeded' } else { 'smoke_failed' }
        }
        Save-Study
        Remove-Item $out -Recurse -Force
        if ($study.observations.Count -eq 1) {
            if ($row.status -ne 'succeeded') { Add-BaselineGateSkips $study; break }
            $study.baseline_gate = 'passed; first CI-default full build, version and nonzero core/imgproc smoke passed'
        }
    }
    $study.status = Get-ExperimentOutcome $study.observations
} catch {
    $study.status = 'harness_failed'
    $study.error = $_.ToString()
    if ($study.observations.Count -eq 1 -and $study.observations[0].status -ne 'succeeded') {
        $study.observations[0].status = 'harness_failed'
        Add-BaselineGateSkips $study
    }
    $_ | Out-String | Set-Content (Join-Path $evidence 'harness-error.txt')
    throw
} finally {
    Save-Study
    $summary = @('| Case | Observation | Status | Configure s | Advisor s | Build s | End-to-end s | Production stages s | Objects |',
        '|---|---|---|---:|---:|---:|---:|---:|---:|')
    foreach ($r in $study.observations) {
        $durations = @{}
        foreach ($name in @('ConfigureSeconds','AdvisorSeconds','BuildSeconds','EndToEndSeconds','ProductionStageSeconds')) {
            $durations[$name] = if ($r.Contains($name)) { '{0:F3}' -f $r[$name] } else { '—' }
        }
        $objects = if ($r.Contains('object_count')) { $r.object_count } else { '—' }
        $summary += "| $($r.case) | $($r.id) | $($r.status) | $($durations.ConfigureSeconds) | $($durations.AdvisorSeconds) | $($durations.BuildSeconds) | $($durations.EndToEndSeconds) | $($durations.ProductionStageSeconds) | $objects |"
    }
    $summary | Set-Content (Join-Path $evidence 'summary.md')
    $summary | Out-File $env:GITHUB_STEP_SUMMARY -Append
    $summary | ForEach-Object { Write-Host $_ }
    Write-Host ('FINAL_STUDY ' + ($study | ConvertTo-Json -Depth 30 -Compress))
}
if ($study.status -ne 'completed') { throw "Experiment did not complete successfully: $($study.status). See per-observation records." }
