#requires -Version 7.2
<#
.SYNOPSIS
Bounded, correctness-only world PCH regression on windows-11-arm.
.DESCRIPTION
Run from the CI checkout: pwsh -File .\ci\world-pch-delivery\Regression.ps1
Reads plan.json (baseline_commit, candidate_commit, product_repository).
Uses one fresh product clone; never consumes Paired.ps1 outputs. Builds only
the candidate ARM64 PCH-on expanded workload. Other gates are configure-only.
All external processes use the existing kill-on-close owned-command harness.
Evidence is written beneath delivery-evidence\regression, including failures.
Use -DispatchOnly for only the optional x64 generated-command proof; this mode
does not rerun or import any prior ARM64 correctness results.
Use -SummaryOnly for a diagnostic-only follow-up: eight ARM64 configurations
and two reconfigurations, without workload builds, tests, install or x64 work.
#>
[CmdletBinding()]
param(
    [string]$PlanPath = (Join-Path $PSScriptRoot 'plan.json'),
    [switch]$DispatchOnly,
    [switch]$SummaryOnly
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($DispatchOnly -and $SummaryOnly) { throw 'DispatchOnly and SummaryOnly are mutually exclusive.' }
if (-not $IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or
    $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:RUNNER_OS -cne 'Windows' -or
    $env:RUNNER_ARCH -cne 'ARM64' -or
    [Runtime.InteropServices.RuntimeInformation]::OSArchitecture -ne 'Arm64' -or
    [Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture -ne 'Arm64' -or
    [Environment]::OSVersion.Version.Build -lt 22000 -or
    -not $env:GITHUB_WORKSPACE -or -not $env:GITHUB_RUN_ID -or -not $env:GITHUB_RUN_ATTEMPT) {
    throw 'Only native Windows 11 ARM64 PowerShell on a genuine GitHub-hosted Actions runner is permitted.'
}
$PSNativeCommandUseErrorActionPreference = $false
$repo = Split-Path (Split-Path $PSScriptRoot)
$plan = Get-Content -LiteralPath $PlanPath -Raw | ConvertFrom-Json
$productRepository = $plan.product_repository -creplace '^https://github\.com/', '' -creplace '\.git$', ''
if ($plan.baseline_commit -cne '96f1c178ca931d3b6880dbd9345d979c3aedc772' -or
    $plan.candidate_commit -cnotmatch '^[0-9a-f]{40}$' -or
    $plan.candidate_commit -ceq $plan.baseline_commit -or
    $productRepository -cne 'yeelam-gordon/opencv') {
    throw 'Plan must identify the agreed current5.x baseline, a distinct full candidate SHA, and yeelam-gordon/opencv.'
}
$root = Join-Path $env:GITHUB_WORKSPACE "world-pch-regression-$($env:GITHUB_RUN_ID)-$($env:GITHUB_RUN_ATTEMPT)"
$evidence = Join-Path $repo 'ten-core-evidence\regression'
if ((Test-Path $root) -or (Test-Path $evidence)) { throw 'Regression root and evidence must both be fresh; refusing reuse or deletion.' }
New-Item -ItemType Directory -Path $root, $evidence | Out-Null
. (Join-Path $repo 'ci\advisor-study\Harness.ps1')
$summary = [ordered]@{
    status = 'running'
    scope = $(if ($DispatchOnly) { 'dispatch-only' } else { 'full' })
    arm64_checks = $(if ($DispatchOnly) { 'not-run' } else { 'pending' })
    baseline_commit = $plan.baseline_commit
    candidate_commit = $plan.candidate_commit
    product_repository = $plan.product_repository
    workflow_commit = $env:GITHUB_SHA
    run_id = $env:GITHUB_RUN_ID
    run_attempt = $env:GITHUB_RUN_ATTEMPT
    runner_name = $env:RUNNER_NAME
    runner_environment = $env:RUNNER_ENVIRONMENT
    runner_arch = $env:RUNNER_ARCH
    image_os = $env:ImageOS
    image_version = $env:ImageVersion
    workload = 'Correctness only: core,imgproc,imgcodecs world + ts and its highgui/videoio dependencies, BUILD_TESTS=ON, Release, shared, native ARM64'
    bounds = '10 ARM64 configure invocations (including two reconfigures), at most 1 x64 configure, 1 expanded build, 3 native test processes, 1 install, 1 consumer configure/build/run'
    checks = @()
    gaps = @(
        'Not a full OpenCV test suite, dependency/platform matrix or performance result.',
        'Only the candidate PCH-on workload is compiled here; baseline and PCH-off builds belong to the separate paired workload.',
        'x64 Ninja dispatch is generated-command proof only, never an emulated or cross-architecture workload build/execution.'
        'x64 compiler/SIMD probes compile/archive static libraries; x64 linking, CRT completeness and runtime behavior are not verified.'
        'Ninja is configure-only on x64; ARM64 Ninja workload builds and unsupported-compiler gates are not exercised.'
    )
}
if ($DispatchOnly) {
    $summary.workload = 'Dispatch-only: one optional x64 Ninja configure and generated-command inspection; no OpenCV workload build or execution.'
    $summary.bounds = '0 ARM64 configures/builds/tests/installs/consumer checks; at most 1 x64 configure with real static-library compiler/SIMD probes.'
    $summary.gaps = @(
        'ARM64 correctness checks are not rerun or imported here. This result is not a full regression-cohort pass.'
        'x64 compiler/SIMD probes compile/archive only; x64 linking, CRT completeness and runtime behavior are not verified.'
        'No full test suite, performance comparison, ARM64 Ninja workload build or unsupported-compiler/platform matrix.'
    )
}
if ($SummaryOnly) {
    $summary.scope = 'configure-summary-only'
    $summary.arm64_checks = 'configure-only-pending'
    $summary.workload = 'Configure-summary follow-up only; no OpenCV workload compilation, accuracy tests, install or consumer execution.'
    $summary.bounds = '10 ARM64 configures (eight fresh plus ON/OFF/ON reconfigure); no x64 configure, workload build, tests or install.'
    $summary.gaps = @('This result validates the diagnostic-only follow-up, not a new performance measurement or rerun of120 tests.')
}
function Save-Summary {
    $summary | ConvertTo-Json -Depth 20 | Set-Content (Join-Path $evidence 'regression.json')
}
function Add-Check([string]$Name, $Details) {
    $summary.checks += [ordered]@{name = $Name; status = 'passed'; details = $Details}
    Save-Summary
}
function Assert-PchSummary([string]$Name, [bool]$Enabled) {
    $lines = @(Get-Content (Join-Path $evidence "$Name.stdout.txt") |
        Where-Object { $_ -match '^\s*--\s+Precompiled headers:\s+(YES|NO)\s*$' })
    $expected = if ($Enabled) { 'YES' } else { 'NO' }
    if ($lines.Count -ne 1 -or $lines[0] -notmatch "\b$expected\s*$") {
        throw "Unexpected PCH configure summary for $Name (expected $expected): $lines"
    }
    Add-Check "$Name-summary" @{expected = $expected; actual_line = $lines[0]}
}
function Invoke-Checked([string]$Name, [string]$File, [string[]]$Arguments, [int]$Seconds = 600) {
    if (-not $File -or -not [IO.Path]::IsPathFullyQualified($File) -or
        -not (Test-Path -LiteralPath $File -PathType Leaf)) {
        throw "$Name executable must resolve to one existing absolute file: $File"
    }
    $result = Invoke-Logged -File $File -Arguments $Arguments -Prefix (Join-Path $evidence $Name) -TimeoutSeconds $Seconds
    if ($result.timed_out -or $result.exit_code -ne 0) { throw "$Name failed; inspect owned-command logs." }
}
function Assert-Cache([string]$Build, [string]$Key, [string]$Value) {
    $escaped = [regex]::Escape($Key)
    $entry = @(Get-Content (Join-Path $Build 'CMakeCache.txt') | Where-Object { $_ -match "^${escaped}:[^=]+=" })
    if ($entry.Count -ne 1 -or ($entry[0] -split '=', 2)[1] -cne $Value) {
        throw "Unexpected cache preference $Key (wanted $Value): $entry"
    }
}
function Assert-Compiler([string]$Build, [string]$Arch, [string]$Label) {
    $files = @(Get-ChildItem (Join-Path $Build 'CMakeFiles') -Recurse -Filter CMakeCXXCompiler.cmake -File)
    if ($files.Count -ne 1) { throw "Ambiguous CMake compiler selection: $Build" }
    $text = Get-Content $files[0].FullName -Raw
    Copy-Item $files[0].FullName (Join-Path $evidence "$Label-CMakeCXXCompiler.cmake")
    $path = [regex]::Match($text, '(?m)^set\(CMAKE_CXX_COMPILER "([^"]+)"\)').Groups[1].Value.Replace('/', '\')
    $expected = Join-Path (Split-Path (Split-Path $selected.compiler_path)) "$Arch\cl.exe"
    if ($path -ine $expected -or $text -notmatch 'set\(CMAKE_CXX_COMPILER_ID "MSVC"\)' -or
        $text -notmatch 'set\(CMAKE_CXX_COMPILER_VERSION "19\.44\.' ) {
        throw "CMake selected an unapproved compiler: $path (expected $expected)"
    }
}
function Get-Project([string]$Path) {
    [xml]$xml = Get-Content -LiteralPath $Path -Raw
    return ,$xml
}
function Assert-NoPch([xml]$Project, [string]$Label) {
    $active = @($Project.SelectNodes("//*[local-name()='PrecompiledHeader']") |
        Where-Object { $_.InnerText -in @('Create', 'Use') })
    if ($active.Count) { throw "$Label unexpectedly creates or uses a PCH." }
    if ($Project.OuterXml -match '(?i)(?:/Y[cu]|cmake_pch\.(?:h|hxx|cxx)|/FI[^<]*cmake_pch)') {
        throw "$Label contains unexpected PCH flags or sources."
    }
}
function Get-EffectivePch([xml]$Project, [System.Xml.XmlElement]$Item, [string]$Arch) {
    $value = ''
    foreach ($definition in $Project.SelectNodes("/*[local-name()='Project']/*[local-name()='ItemDefinitionGroup']")) {
        if (-not $definition.GetAttribute('Condition') -or $definition.GetAttribute('Condition').Contains("Release|$Arch")) {
            foreach ($node in $definition.SelectNodes("./*[local-name()='ClCompile']/*[local-name()='PrecompiledHeader']")) {
                $value = $node.InnerText
            }
        }
    }
    foreach ($node in $Item.SelectNodes("./*[local-name()='PrecompiledHeader']")) {
        if (-not $node.GetAttribute('Condition') -or $node.GetAttribute('Condition').Contains("Release|$Arch")) {
            $value = $node.InnerText
        }
    }
    $value
}
function Assert-Projects([string]$Build, [bool]$Enabled, [bool]$World, [string]$Arch, [string]$Label, [bool]$IncludeCore = $true) {
    $projects = @(Get-ChildItem (Join-Path $Build 'modules') -Recurse -Filter '*.vcxproj' -File)
    Copy-Item (Join-Path $Build 'CMakeCache.txt') (Join-Path $evidence "$Label-CMakeCache.txt")
    $worlds = @($projects | Where-Object Name -EQ 'opencv_world.vcxproj')
    if (-not $World) {
        if ($worlds.Count) { throw 'World-OFF configure still generated opencv_world.' }
        $core = @($projects | Where-Object Name -EQ 'opencv_core.vcxproj')
        if ($core.Count -ne 1) { throw 'World-OFF configure did not generate the modular core target.' }
        Copy-Item $core[0].FullName (Join-Path $evidence "$Label-opencv_core.vcxproj")
        Add-Check $Label 'World absent; modular core present.'
        return
    }
    if ($worlds.Count -ne 1) { throw "$Label did not generate exactly one world project." }
    $project = Get-Project $worlds[0].FullName
    Copy-Item $worlds[0].FullName (Join-Path $evidence "$Label-opencv_world.vcxproj")
    if ($Enabled) {
        $create = @($project.SelectNodes("//*[local-name()='PrecompiledHeader']") | Where-Object InnerText -EQ 'Create')
        $use = @($project.SelectNodes("//*[local-name()='PrecompiledHeader']") | Where-Object InnerText -EQ 'Use')
        if (-not $create.Count -or -not $use.Count) { throw "$Label has no native PCH creation/use metadata." }
        $headers = @(Get-ChildItem (Join-Path $Build 'modules\world') -Recurse -Filter cmake_pch.hxx -File)
        if (-not $headers.Count) { throw 'No generated C++ PCH header.' }
        foreach ($header in $headers) {
            $headerText = Get-Content $header.FullName -Raw
            if (([regex]::Matches($headerText, 'stl_pch\.hpp')).Count -ne 1 -or
                ([regex]::Matches($headerText, 'opencv2[/\\]core\.hpp')).Count -ne [int]$IncludeCore -or
                $headerText -match 'precomp\.hpp') {
                throw 'World PCH must include the STL wrapper once and public core exactly when requested.'
            }
            $stlText = Get-Content (Join-Path $source 'modules\world\src\stl_pch.hpp') -Raw
            $stlIncludes = @([regex]::Matches($stlText, '(?m)^#include <([^>]+)>') | ForEach-Object { $_.Groups[1].Value })
            if (($stlIncludes -join ',') -cne 'algorithm,cmath,functional,limits,memory,mutex,ostream,string,utility,vector') {
                throw 'Expected exact TEN STL profile in the tested candidate.'
            }
            Copy-Item $headers[0].FullName (Join-Path $evidence "$Label-cmake_pch.hxx")
            Copy-Item (Join-Path $source 'modules\world\src\stl_pch.hpp') (Join-Path $evidence "$Label-stl_pch.hpp")
        }
        $items = @($project.SelectNodes("//*[local-name()='ItemGroup']/*[local-name()='ClCompile'][@Include]"))
        $cItems = @($items | Where-Object { $_.GetAttribute('Include') -match '(?i)\.c$' })
        if (-not @($cItems | Where-Object { $_.GetAttribute('Include') -match 'regression-language\.c$' }).Count) {
            throw 'Genuine C fixture missing from world.'
        }
        foreach ($item in $cItems) {
            if ((Get-EffectivePch $project $item $Arch) -in @('Use', 'Create')) { throw 'C source inherited C++ PCH.' }
            if ($item.OuterXml -match '(?i)/Y[cu]|cmake_pch') { throw 'C source has explicit PCH command flags.' }
        }
        foreach ($name in @('matrix.cpp', 'matrix_operations.cpp', 'alloc.cpp')) {
            $matches = @($items | Where-Object { [IO.Path]::GetFileName($_.GetAttribute('Include').Replace('/', '\')) -eq $name })
            if ($matches.Count -ne 1 -or (Get-EffectivePch $project $matches[0] $Arch) -in @('Use', 'Create')) {
                throw "Source-specific settings were not excluded from PCH: $name"
            }
        }
    } else {
        Assert-NoPch $project $Label
    }
    $dispatch = @($projects | Where-Object BaseName -Match '^opencv_(?:world|core|imgproc|imgcodecs)_(?:SSE.*|AVX.*|FP16|NEON.*)$')
    $targetManifest = Get-Content (Join-Path $Build 'regression-targets.tsv')
    Copy-Item (Join-Path $Build 'regression-targets.tsv') (Join-Path $evidence "$Label-targets.tsv")
    foreach ($file in $dispatch) {
        $dispatchProject = Get-Project $file.FullName
        Assert-NoPch $dispatchProject $file.Name
        $compiles = @($dispatchProject.SelectNodes("//*[local-name()='ItemGroup']/*[local-name()='ClCompile'][@Include]"))
        if (-not $compiles.Count) { throw "Empty dispatch OBJECT project: $($file.Name)" }
        if (-not @($targetManifest | Where-Object { $_ -eq "$($file.BaseName)`tOBJECT_LIBRARY" }).Count) {
            throw "Dispatch target is not an OBJECT library: $($file.Name)"
        }
        if ($file.BaseName -match '_AVX2$' -and
            -not @($compiles | Where-Object { $_.GetAttribute('Include') -match '(?i)\.avx2\.cpp$' }).Count) {
            throw "AVX2 OBJECT project contains no actual AVX2 dispatch source: $($file.Name)"
        }
        Copy-Item $file.FullName (Join-Path $evidence "$Label-$($file.Name)")
    }
    if ($Arch -eq 'x64' -and -not $dispatch.Count) { throw 'x64 dispatch configure did not produce any real dispatch OBJECT projects.' }
    if ($Arch -eq 'x64' -and -not @($dispatch | Where-Object BaseName -Match '_AVX2$').Count) {
        throw 'Required real AVX2 dispatch OBJECT project missing.'
    }
    foreach ($file in @($projects | Where-Object BaseName -Match '^opencv_(?:ts|test_.*)$')) {
        Assert-NoPch (Get-Project $file.FullName) $file.Name
    }
    Add-Check $Label @{pch = $Enabled; c_sources = $(if ($Enabled) { $cItems.Count } else { 0 }); dispatch_projects = @($dispatch | ForEach-Object Name)}
}

Save-Summary
try {
    $inventory = @(Get-InstalledCompilerInventory)
    $inventory | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $evidence 'compiler-inventory.json')
    $selected = Select-CompatibleCompiler @($inventory | Where-Object toolset_directory -CEQ '14.44.35207')
    if ($selected.toolset_directory -cne '14.44.35207' -or
        $selected.compiler_file_version -notmatch '^19\.44\.' -or
        $selected.visual_studio_version -notmatch '^18\.') {
        throw 'Exact already-installed v143 14.44.35207 / MSVC 19.44 / VS18 2026 is required; no installs.'
    }
    $summary.toolchain = $selected
    $cmake = (Get-Command cmake.exe -CommandType Application | Select-Object -First 1).Source
    $git = (Get-Command git.exe -CommandType Application | Select-Object -First 1).Source
    $env:OPENCV_DOWNLOAD_PATH = Join-Path $root 'downloads'
    $env:OPENCV_OPENCL_RUNTIME = 'disabled'
    $env:OPENCV_FOR_THREADS_NUM = '2'
    $env:OPENCV_TEST_REQUIRE_DATA = '1'
    $env:OPENCV_TEST_CHECK_OPTIONAL_DATA = '1'
    $env:MSVC_STUDY_VERIFY_CLEANUP = '1'
    $env:CMAKE_BUILD_PARALLEL_LEVEL = '4'
    $source = Join-Path $root 'opencv'
    Invoke-Checked 'source-clone' $git @('clone', '--no-checkout', '--filter=blob:none', '--depth=1', "https://github.com/$productRepository.git", $source)
    Invoke-Checked 'source-fetch' $git @('-C', $source, 'fetch', '--no-tags', '--depth=1', 'origin', $plan.baseline_commit, $plan.candidate_commit)
    Invoke-Checked 'source-checkout' $git @('-C', $source, 'checkout', '--detach', $plan.candidate_commit)
    Invoke-Checked 'source-head' $git @('-C', $source, 'rev-parse', 'HEAD')
    if ((Get-Content (Join-Path $evidence 'source-head.stdout.txt') -Raw).Trim() -cne $plan.candidate_commit) { throw 'Source HEAD differs from candidate.' }
    Invoke-Checked 'source-baseline' $git @('-C', $source, 'cat-file', '-t', $plan.baseline_commit)
    if ((Get-Content (Join-Path $evidence 'source-baseline.stdout.txt') -Raw).Trim() -cne 'commit') { throw 'Baseline did not resolve to a commit.' }
    $hook = (Join-Path $PSScriptRoot 'regression-hook.cmake').Replace('\', '/')
    $install = Join-Path $root 'install'
    $defines = @(
        "-DCMAKE_PROJECT_INCLUDE=$hook", "-DCMAKE_INSTALL_PREFIX=$install",
        '-DBUILD_LIST=core,imgproc,imgcodecs,ts', '-DBUILD_SHARED_LIBS=ON',
        '-DOPENCV_BUILD_TEST_MODULES_LIST=core;imgproc;imgcodecs',
        '-DBUILD_TESTS=ON', '-DBUILD_PERF_TESTS=OFF', '-DBUILD_EXAMPLES=OFF',
        '-DBUILD_opencv_apps=OFF', '-DBUILD_JAVA=OFF', '-DBUILD_opencv_python3=OFF',
        '-DWITH_IPP=OFF', '-DWITH_ITT=OFF', '-DWITH_OPENCL=OFF', '-DWITH_KLEIDICV=OFF',
        '-DWITH_FFMPEG=OFF', '-DWITH_MSMF=OFF', '-DWITH_DSHOW=OFF', '-DWITH_WIN32UI=OFF', '-DWITH_OPENEXR=OFF',
        '-DWITH_JPEG=OFF', '-DWITH_TIFF=OFF', '-DWITH_WEBP=OFF', '-DWITH_JASPER=OFF',
        '-DWITH_AVIF=OFF', '-DWITH_JPEGXL=OFF', '-DWITH_GDAL=OFF', '-DWITH_GDCM=OFF',
        '-DWITH_PNG=ON', '-DBUILD_PNG=ON', '-DBUILD_ZLIB=ON',
        '-DENABLE_PRECOMPILED_HEADERS=ON', '-DBUILD_opencv_world=ON'
    )
    $common = @('-G', 'Visual Studio 18 2026', '-T', $selected.cmake_toolset,
        "-DCMAKE_GENERATOR_INSTANCE=$($selected.visual_studio_instance)") + $defines
    $cases = @(
        @{name = 'default-off'; flags = @(); pch = $false; world = $true; master = 'ON'},
        @{name = 'enabled'; flags = @('-DENABLE_WORLD_PRECOMPILED_HEADERS=ON', '-DOPENCV_WORLD_PCH_INCLUDE_CORE=ON'); pch = $true; world = $true; master = 'ON'},
        @{name = 'master-off'; flags = @('-DENABLE_WORLD_PRECOMPILED_HEADERS=ON', '-DOPENCV_WORLD_PCH_INCLUDE_CORE=ON', '-DENABLE_PRECOMPILED_HEADERS=OFF'); pch = $false; world = $true; master = 'OFF'},
        @{name = 'cmake-disable'; flags = @('-DENABLE_WORLD_PRECOMPILED_HEADERS=ON', '-DOPENCV_WORLD_PCH_INCLUDE_CORE=ON', '-DCMAKE_DISABLE_PRECOMPILE_HEADERS=ON'); pch = $false; world = $true; master = 'ON'},
        @{name = 'skip-builtin'; flags = @('-DENABLE_WORLD_PRECOMPILED_HEADERS=ON', '-DOPENCV_WORLD_PCH_INCLUDE_CORE=ON', '-DOPENCV_SKIP_CMAKE_BUILTIN_PCH=ON'); pch = $false; world = $true; master = 'ON'},
        @{name = 'world-off'; flags = @('-DENABLE_WORLD_PRECOMPILED_HEADERS=ON', '-DOPENCV_WORLD_PCH_INCLUDE_CORE=ON', '-DBUILD_opencv_world=OFF'); pch = $false; world = $false; master = 'ON'},
        @{name = 'stl-only'; flags = @('-DENABLE_WORLD_PRECOMPILED_HEADERS=ON'); pch = $true; world = $true; master = 'ON'},
        @{name = 'core-without-world-master'; flags = @('-DOPENCV_WORLD_PCH_INCLUDE_CORE=ON'); pch = $false; world = $true; master = 'ON'}
    )
    if (-not $DispatchOnly) {
    foreach ($case in $cases) {
        $build = Join-Path $root $case.name
        Invoke-Checked "$($case.name)-configure" $cmake (@('-S', $source, '-B', $build, '-A', 'ARM64') + $common + $case.flags)
        Assert-Compiler $build 'arm64' $case.name
        Assert-Cache $build 'ENABLE_PRECOMPILED_HEADERS' $case.master
        if ($case.name -eq 'default-off') { Assert-Cache $build 'ENABLE_WORLD_PRECOMPILED_HEADERS' 'OFF' }
        Assert-Projects $build $case.pch $case.world 'ARM64' $case.name ($case.name -ne 'stl-only')
        if ($SummaryOnly -and $case.world) { Assert-PchSummary "$($case.name)-configure" $case.pch }
    }
    $build = Join-Path $root 'enabled'
    if (-not $SummaryOnly) {
    Invoke-Checked 'expanded-build' $cmake @('--build', $build, '--config', 'Release', '--parallel', '4',
        '--target', 'opencv_world', 'opencv_test_core', 'opencv_test_imgproc', 'opencv_test_imgcodecs',
        '--verbose', '--', '/v:normal', '/p:MultiProcCL=true', '/p:MultiProcMaxCount=4',
        '/p:EnforceProcessCountAcrossBuilds=true', '/p:EnableClServerMode=true') 3000
    $commands = @(Get-Content (Join-Path $evidence 'expanded-build.stdout.txt') |
        Where-Object { $_ -match '(?i)(?:^|[\\/"\s])cl\.exe"?\s' })
    if (-not @($commands | Where-Object { $_ -match '(?i)\s/Yc' }).Count -or
        -not @($commands | Where-Object { $_ -match '(?i)\s/Yu' }).Count) {
        throw 'Actual compiler command log did not prove both /Yc and /Yu.'
    }
    $commands | Where-Object { $_ -match '(?i)\s/Y[cu]|regression-language\.c|WORLD_PCH_REGRESSION_' } |
        Set-Content (Join-Path $evidence 'compile-command-proof.txt')
    foreach ($pattern in @('regression-language\.c', 'WORLD_PCH_REGRESSION_FLAGS', 'WORLD_PCH_REGRESSION_OPTIONS', 'WORLD_PCH_REGRESSION_DEFINITIONS')) {
        $lines = @($commands | Where-Object { $_ -match $pattern })
        if (-not $lines.Count -or @($lines | Where-Object { $_ -match '(?i)\s/Y[cu]|/FI[^\r\n]*cmake_pch' }).Count) {
            throw "Actual C/source-specific compile isolation was not proven: $pattern"
        }
    }
    Add-Check 'actual-compiler-commands' 'Native /Yc and /Yu present; C and all three source-setting categories compile without PCH.'
    $bin = Join-Path $build 'bin\Release'
    $env:PATH = "$bin;$env:PATH"
    $emptyData = Join-Path $root 'empty-testdata'
    New-Item -ItemType Directory -Path $emptyData | Out-Null
    $env:OPENCV_TEST_DATA_PATH = $emptyData
    # These selections use generated inputs/reference calculations only. Avoid
    # broad resize/smoothing/Bayer wildcards: adjacent tests require image files.
    $coreFilters = @(
        'Core_Mat.zeros', 'Core_Mat.empty', 'Core_Mat.push_back',
        'Core_DFT.complex_output', 'Core_DFT.complex_output2',
        'Core_DFT.sweep_rows', 'Core_DFT.nonzero_rows',
        'Core_AddMixed/ArithmMixedTest.accuracy/*'
    )
    foreach ($operation in @('ConvertScale', 'Add', 'Sub', 'AbsDiff', 'Mul', 'Div',
        'CountNonZero', 'Mean', 'MeanStdDev', 'Sum', 'Norm', 'MinMaxLoc')) {
        $coreFilters += "Core_$operation/ElemWiseTest.accuracy/*"
    }
    $imgprocFilters = @(
        'Imgproc_ConnectedComponents.single_row', 'Imgproc_ConnectedComponents.single_column',
        'Imgproc_FindContours.empty_input', '*Imgproc_FilterSupportedFormats.normal/*',
        'Imgproc/Imgproc_BoxFilterInplaceROI.accuracy/*', 'Imgproc_cvtColor_BE.*',
        'Imgproc_Blur.borderTypes', 'Imgproc_Blur.inplace_roi', 'Imgproc_GaussianBlur.borderTypes',
        'GaussianBlur_Bitexact.Linear8U', 'GaussianBlur_Bitexact.Linear16U',
        'Resize_Bitexact.Nearest8U', 'Resize_Bitexact.NearestExact_PillowCompat'
    )
    $tests = @(
        @{module = 'core'; filter = $coreFilters -join ':'; minimum = 31
            mandatory = @('Core_Mat.zeros', 'Core_Mat.empty', 'Core_Mat.push_back', 'Core_DFT.complex_output2')
            groups = @(
                @{pattern = 'Core_*/ElemWiseTest.accuracy/*'; minimum = 12},
                @{pattern = 'Core_AddMixed/ArithmMixedTest.accuracy/*'; minimum = 12},
                @{pattern = 'Core_DFT.*'; minimum = 4}
            )},
        @{module = 'imgproc'; filter = $imgprocFilters -join ':'; minimum = 80
            mandatory = @('Imgproc_ConnectedComponents.single_row', 'Imgproc_ConnectedComponents.single_column',
                'Imgproc_FindContours.empty_input', 'GaussianBlur_Bitexact.Linear8U',
                'GaussianBlur_Bitexact.Linear16U', 'Resize_Bitexact.Nearest8U',
                'Resize_Bitexact.NearestExact_PillowCompat')
            groups = @(
                @{pattern = '*Imgproc_FilterSupportedFormats.normal/*'; minimum = 13},
                @{pattern = 'Imgproc/Imgproc_BoxFilterInplaceROI.accuracy/*'; minimum = 18},
                @{pattern = 'Imgproc_cvtColor_BE.*'; minimum = 40}
            )},
        @{module = 'imgcodecs'; filter = 'Imgcodecs_Bool.imwrite_true_maps_to_255'; minimum = 1
            mandatory = @('Imgcodecs_Bool.imwrite_true_maps_to_255'); groups = @()}
    )
    foreach ($test in $tests) {
        $xmlPath = Join-Path $evidence "native-$($test.module).xml"
        Invoke-Checked "native-$($test.module)" (Join-Path $bin "opencv_test_$($test.module).exe") @(
            "--gtest_filter=$($test.filter)", "--gtest_output=xml:$xmlPath", '--test_threads=2') 600
        [xml]$report = Get-Content $xmlPath -Raw
        $executed = @($report.SelectNodes('//testcase'))
        if ($executed.Count -lt $test.minimum -or
            @($executed | Where-Object { $_.GetAttribute('status') -ne 'run' -or
                $_.GetAttribute('result') -eq 'suppressed' -or $_.SelectNodes('./skipped|./failure|./error').Count }).Count) {
            throw "Native $($test.module) tests were missing, skipped or failed."
        }
        $names = @($executed | ForEach-Object { $_.GetAttribute('classname') + '.' + $_.GetAttribute('name') })
        foreach ($required in $test.mandatory) {
            if ($required -cnotin $names) { throw "Required native accuracy test was not executed: $required" }
        }
        foreach ($group in $test.groups) {
            if (@($names | Where-Object { $_ -clike $group.pattern }).Count -lt $group.minimum) {
                throw "Required numerical coverage missing: $($group.pattern)"
            }
        }
        Add-Check "native-$($test.module)" @{filter = $test.filter; executed = $executed.Count
            minimum_required = $test.minimum; skipped = 0; external_data = $false}
    }
    Invoke-Checked 'install' $cmake @('--install', $build, '--config', 'Release') 300
    $packageFiles = @(Get-ChildItem $install -Recurse -Filter OpenCVConfig.cmake -File)
    $packages = @($packageFiles | Where-Object { Test-Path (Join-Path $_.DirectoryName 'OpenCVModules.cmake') })
    if ($packages.Count -ne 1) { throw 'Could not identify unique installed architecture-specific OpenCV package.' }
    $consumerSource = Join-Path $root 'consumer-source'
    $consumerBuild = Join-Path $root 'consumer-build'
    New-Item -ItemType Directory -Path $consumerSource | Out-Null
    Copy-Item (Join-Path $PSScriptRoot 'regression-consumer.cmake') (Join-Path $consumerSource 'CMakeLists.txt')
    Copy-Item (Join-Path $PSScriptRoot 'regression-consumer.cpp') $consumerSource
    Invoke-Checked 'consumer-configure' $cmake @('-S', $consumerSource, '-B', $consumerBuild,
        '-G', 'Visual Studio 18 2026', '-A', 'ARM64', '-T', $selected.cmake_toolset,
        "-DCMAKE_GENERATOR_INSTANCE=$($selected.visual_studio_instance)", "-DOpenCV_DIR=$($packages[0].DirectoryName)")
    Assert-Compiler $consumerBuild 'arm64' 'consumer'
    Invoke-Checked 'consumer-build' $cmake @('--build', $consumerBuild, '--config', 'Release', '--parallel', '4') 300
    $dlls = @(Get-ChildItem $install -Recurse -Filter '*opencv_world*.dll' -File |
        Where-Object Name -Match '^(?:lib)?opencv_world\d+\.dll$')
    if ($dlls.Count -ne 1) { throw 'Expected exactly one installed Release world DLL.' }
    Copy-Item $dlls[0].FullName (Join-Path $consumerBuild 'Release')
    # Do not let the installed-consumer check resolve a DLL from the build tree.
    $env:PATH = ($env:PATH -split ';' | Where-Object { $_ -ine $bin }) -join ';'
    Invoke-Checked 'consumer-run' (Join-Path $consumerBuild 'Release\world_pch_consumer.exe') @() 60
    Add-Check 'installed-consumer' 'Installed OpenCV 5 package: matrix product, PNG roundtrip, Gaussian blur, DFT roundtrip, SVD.'
    }
    foreach ($toggle in @(@{name = 'reconfigure-off'; value = 'OFF'; pch = $false}, @{name = 'reconfigure-on'; value = 'ON'; pch = $true})) {
        # Intentionally do not pass the master preference again.
        Invoke-Checked "$($toggle.name)-configure" $cmake @('-S', $source, '-B', $build, "-DENABLE_WORLD_PRECOMPILED_HEADERS=$($toggle.value)")
        Assert-Cache $build 'ENABLE_PRECOMPILED_HEADERS' 'ON'
        Assert-Projects $build $toggle.pch $true 'ARM64' $toggle.name
        if ($SummaryOnly) { Assert-PchSummary "$($toggle.name)-configure" $toggle.pch }
    }
    $summary.arm64_checks = if ($SummaryOnly) { 'configure-only-passed' } else { 'passed' }
    }
    if (-not $SummaryOnly) {
    $crossCompiler = Join-Path (Split-Path (Split-Path $selected.compiler_path)) 'x64\cl.exe'
    $vcvars = Join-Path $selected.visual_studio_instance 'VC\Auxiliary\Build\vcvarsall.bat'
    $ninjaCommand = Get-Command ninja.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    $ninja = if ($ninjaCommand) { $ninjaCommand.Source } else {
        Join-Path $selected.visual_studio_instance 'Common7\IDE\CommonExtensions\Microsoft\CMake\Ninja\ninja.exe'
    }
    if ((Test-Path -LiteralPath $crossCompiler -PathType Leaf) -and
        (Test-Path -LiteralPath $vcvars -PathType Leaf) -and
        (Test-Path -LiteralPath $ninja -PathType Leaf)) {
        if ((Get-Item $crossCompiler).VersionInfo.FileVersion -notmatch '^19\.44\.') { throw 'Installed cross compiler has wrong version.' }
        $crossBuild = Join-Path $root 'x64-dispatch'
        $crossArguments = @('-S', $source, '-B', $crossBuild, '-G', 'Ninja',
            "-DCMAKE_MAKE_PROGRAM=$ninja", "-DCMAKE_C_COMPILER=$crossCompiler", "-DCMAKE_CXX_COMPILER=$crossCompiler",
            '-DCMAKE_SYSTEM_NAME=Windows', '-DCMAKE_SYSTEM_PROCESSOR=AMD64',
            '-DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY',
            '-DCMAKE_BUILD_TYPE=Release', '-DCMAKE_EXPORT_COMPILE_COMMANDS=ON') + $defines +
            @('-DENABLE_WORLD_PRECOMPILED_HEADERS=ON', '-DOPENCV_WORLD_PCH_INCLUDE_CORE=ON', '-DBUILD_TESTS=OFF',
                '-DCPU_BASELINE=SSE2', '-DCPU_DISPATCH=AVX2', '-DCPU_DISPATCH_REQUIRE=AVX2')
        $env:WORLD_PCH_REGRESSION_VCVARS = $vcvars
        $env:WORLD_PCH_REGRESSION_CMAKE_COMMAND =
            [OpenCvAdvisorExperiment.OwnedCommand]::FormatCommand($cmake, $crossArguments)
        [ordered]@{vcvars = $vcvars; vcvars_arguments = 'arm64_x64 -vcvars_ver=14.44.35207'
            ninja = $ninja; cmake_command = $env:WORLD_PCH_REGRESSION_CMAKE_COMMAND} |
            ConvertTo-Json | Set-Content (Join-Path $evidence 'x64-dispatch-inputs.json')
        try {
            # The batch fixture keeps vcvars and configure in the same owned process.
            Invoke-Checked 'x64-dispatch-configure' $env:ComSpec @('/d', '/c',
                (Join-Path $PSScriptRoot 'regression-x64-configure.cmd'))
        } finally {
            $env:WORLD_PCH_REGRESSION_VCVARS = $null
            $env:WORLD_PCH_REGRESSION_CMAKE_COMMAND = $null
        }
        Assert-Compiler $crossBuild 'x64' 'x64-dispatch'
        Assert-Cache $crossBuild 'CMAKE_GENERATOR' 'Ninja'
        Assert-Cache $crossBuild 'CMAKE_TRY_COMPILE_TARGET_TYPE' 'STATIC_LIBRARY'
        Assert-Cache $crossBuild 'ENABLE_PRECOMPILED_HEADERS' 'ON'
        $compilationDatabase = Join-Path $crossBuild 'compile_commands.json'
        $entries = @(Get-Content $compilationDatabase -Raw | ConvertFrom-Json)
        $worldEntries = @($entries | Where-Object { $_.command -match '(?i)[/\\]opencv_world\.dir[/\\]' })
        $dispatchEntries = @($worldEntries | Where-Object { $_.file -match '(?i)\.avx2\.cpp$' })
        if (-not $dispatchEntries.Count) { throw 'Ninja generated no actual world AVX2 dispatch compile entries.' }
        $noPchPattern = '(?i)(?:^|\s)[/-]Y[cu]|[/-]FI[^\r\n]*cmake_pch'
        foreach ($entry in $dispatchEntries) {
            if (-not (Test-Path -LiteralPath $entry.file.Replace('/', '\') -PathType Leaf) -or
                $entry.command -match $noPchPattern) {
                throw "AVX2 dispatch source missing or using a PCH: $($entry.file)"
            }
        }
        $baselineEntries = @($worldEntries | Where-Object {
            $_.file -match '(?i)\.cpp$' -and $_.file -notmatch '(?i)\.avx2\.cpp$' -and
            $_.command -match '(?i)(?:^|\s)[/-]Yu'
        })
        $creationEntries = @($worldEntries | Where-Object { $_.command -match '(?i)(?:^|\s)[/-]Yc' })
        $cEntries = @($worldEntries | Where-Object { $_.file -match '(?i)regression-language\.c$' })
        if (-not $baselineEntries.Count -or -not $creationEntries.Count -or $cEntries.Count -ne 1 -or
            $cEntries[0].command -match $noPchPattern) {
            throw 'Ninja world command database did not prove baseline PCH creation/use and C isolation.'
        }
        Copy-Item $compilationDatabase (Join-Path $evidence 'x64-dispatch-compile_commands.json')
        Copy-Item (Join-Path $crossBuild 'CMakeCache.txt') (Join-Path $evidence 'x64-dispatch-CMakeCache.txt')
        @($creationEntries[0], $baselineEntries[0], $cEntries[0]) + $dispatchEntries |
            ConvertTo-Json -Depth 6 | Set-Content (Join-Path $evidence 'x64-dispatch-command-proof.json')
        Add-Check 'x64-dispatch' @{generator = 'Ninja'; dispatched_sources = $dispatchEntries.Count
            baseline_pch_users = $baselineEntries.Count; pch_creators = $creationEntries.Count
            c_sources_without_pch = $cEntries.Count; workload_built = $false
            try_compile_target_type = 'STATIC_LIBRARY'; linking_verified = $false; runtime_verified = $false}
    } else {
        $missing = @(
            if (-not (Test-Path -LiteralPath $crossCompiler -PathType Leaf)) { 'Hostarm64\x64 v143 compiler' }
            if (-not (Test-Path -LiteralPath $vcvars -PathType Leaf)) { 'vcvarsall.bat' }
            if (-not (Test-Path -LiteralPath $ninja -PathType Leaf)) { 'Ninja' }
        ) -join ', '
        $summary.gaps += "Optional x64 Ninja dispatch proof skipped; already-installed prerequisites missing: $missing. No installation attempted."
        $summary.checks += @{name = 'x64-dispatch'; status = 'skipped'; reason = "Installed prerequisites unavailable: $missing"}
    }
    }
    $summary.status = 'passed'
} catch {
    $summary.status = 'failed'
    $summary.error = $_.Exception.ToString()
    throw
} finally {
    Save-Summary
    Write-Host ('REGRESSION_RESULT ' + ($summary | ConvertTo-Json -Depth 20 -Compress))
}
