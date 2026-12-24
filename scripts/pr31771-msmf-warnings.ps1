$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

function Invoke-Checked {
    param([string] $Program, [string[]] $Arguments)
    Write-Host "$Program $($Arguments -join ' ')"
    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Program exited with $LASTEXITCODE" }
}

$workspace = $env:GITHUB_WORKSPACE
$evidence = Join-Path $workspace 'evidence'
New-Item $evidence -ItemType Directory | Out-Null
$runner = "Runner $env:RUNNER_ENVIRONMENT $env:RUNNER_OS/$env:RUNNER_ARCH image $env:ImageOS $env:ImageVersion"
$runner | Tee-Object "$evidence\provenance.log" | Write-Host
if ($env:RUNNER_OS -ne 'Windows' -or $env:RUNNER_ARCH -ne 'X64' -or
    $env:RUNNER_ENVIRONMENT -ne 'github-hosted') {
    throw 'Expected a standard GitHub-hosted Windows x64 VM'
}

$head = '5a349bfc41354fc47501a5d5c98bda667e25a393'
$base = '7c255ac05dcf30a2ede420326bf67a0710614802'
$src = Join-Path $workspace 'opencv'
Invoke-Checked git @('init', '--quiet', $src)
Invoke-Checked git @('-C', $src, 'config', 'core.autocrlf', 'false')
Invoke-Checked git @('-C', $src, 'fetch', '--depth=1', 'https://github.com/opencv/opencv.git',
    "${head}:refs/verification/pr31771-head", "${base}:refs/verification/pr31771-base")
Invoke-Checked git @('-C', $src, 'checkout', '--detach', $head)
$actualHead = Invoke-Checked git @('-C', $src, 'rev-parse', 'HEAD')
if ($actualHead -ne $head) { throw "Unexpected source revision $actualHead" }
Invoke-Checked git @('-C', $src, 'cat-file', '-e', "$base^{commit}")
$parent = ((Invoke-Checked git @('-C', $src, 'cat-file', '-p', 'HEAD')) -match '^parent [0-9a-f]{40}$') -replace '^parent '
if (Invoke-Checked git @('-C', $src, 'status', '--porcelain')) {
    throw 'Source is not at the clean, exact PR revision'
}
$tree = Invoke-Checked git @('-C', $src, 'rev-parse', 'HEAD^{tree}')
"Product head=$head tree=$tree parent=$parent; expected upstream base=$base (not built)" |
    Tee-Object -Append "$evidence\provenance.log" | Write-Host

$vsWhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = Invoke-Checked $vsWhere @('-latest', '-products', '*', '-version', '[17.0,18.0)',
    '-requires', 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64', '-format', 'json') |
    ConvertFrom-Json
if (-not $vs.installationPath) { throw 'Preinstalled VS2022 C++ toolchain was not found' }
$vs | Select-Object installationPath, installationVersion, productId | ConvertTo-Json |
    Tee-Object -Append "$evidence\provenance.log" | Write-Host
Invoke-Checked cmake @('--version') | Tee-Object -Append "$evidence\provenance.log" | Write-Host

$options = @('-G', 'Visual Studio 17 2022', '-A', 'x64', '-T', 'v143,host=x64',
    "-DCMAKE_GENERATOR_INSTANCE=$($vs.installationPath),version=$($vs.installationVersion)",
    '-DCMAKE_CXX_STANDARD=17', '-DCMAKE_CXX_STANDARD_REQUIRED=ON',
    '-DBUILD_LIST=core,imgproc,videoio,world', '-DBUILD_opencv_world=ON',
    '-DBUILD_SHARED_LIBS=ON', '-DBUILD_TESTS=OFF', '-DBUILD_PERF_TESTS=OFF',
    '-DBUILD_EXAMPLES=OFF', '-DBUILD_DOCS=OFF', '-DBUILD_opencv_java=OFF',
    '-DBUILD_opencv_python3=OFF', '-DBUILD_JAVA=OFF',
    '-DOPENCV_WARNINGS_ARE_ERRORS=OFF', '-DCMAKE_COMPILE_WARNING_AS_ERROR=OFF',
    '-DVIDEOIO_ENABLE_PLUGINS=OFF', '-DWITH_MSMF=ON', '-DWITH_MSMF_DXVA=ON',
    '-DWITH_FFMPEG=OFF', '-DWITH_IPP=OFF')

$results = [ordered]@{}
foreach ($arm in @('OFF', 'ON')) {
    $build = Join-Path $workspace "build-$arm"
    if (Test-Path $build) { throw "Not a fresh build directory: $build" }
    $result = [ordered]@{configure = $null; build = $null; worldDll = @(); msmfObject = @()}
    $results[$arm] = $result
    $configure = @('-S', $src, '-B', $build) + $options + "-DENABLE_PRECOMPILED_HEADERS=$arm"
    "cmake $($configure | ConvertTo-Json -Compress)" |
        Tee-Object "$evidence\commands-$arm.log" | Write-Host
    & cmake @configure 2>&1 | Tee-Object "$evidence\configure-$arm.log" | Out-Host
    $result.configure = $LASTEXITCODE
    if ($result.configure -ne 0) { continue }
    Copy-Item "$build\CMakeCache.txt" "$evidence\CMakeCache-$arm.txt"
    Copy-Item "$build\modules\world\opencv_world.vcxproj" "$evidence\opencv_world-$arm.vcxproj"
    Get-ChildItem "$build\CMakeFiles" -Filter CMakeCXXCompiler.cmake -Recurse |
        Select-Object -First 1 | Copy-Item -Destination "$evidence\CMakeCXXCompiler-$arm.cmake"
    Get-ChildItem "$build\modules\world" -Filter cmake_pch.hxx -Recurse |
        Select-Object -First 1 | Copy-Item -Destination "$evidence\cmake_pch-$arm.hxx"

    $buildArgs = @('--build', $build, '--config', 'Release', '--target', 'opencv_world', '--',
        "/maxcpucount:$([Environment]::ProcessorCount)", '/nologo', '/verbosity:minimal',
        "/fileloggerparameters:LogFile=$evidence\msbuild-$arm.log;Verbosity=diagnostic;Encoding=UTF-8")
    "cmake $($buildArgs | ConvertTo-Json -Compress)" |
        Tee-Object -Append "$evidence\commands-$arm.log" | Write-Host
    & cmake @buildArgs 2>&1 | Tee-Object "$evidence\console-$arm.log" | Out-Host
    $result.build = $LASTEXITCODE
    $result.worldDll = @(Get-ChildItem "$build\bin\Release" -Filter '*opencv_world*.dll' -File -ErrorAction SilentlyContinue |
        ForEach-Object FullName)
    $result.msmfObject = @(Get-ChildItem "$build\modules\world" -Recurse -Filter 'cap_msmf.obj' -File |
        ForEach-Object FullName)
    $sdk = Select-String -Path "$evidence\opencv_world-$arm.vcxproj" -Pattern '<WindowsTargetPlatformVersion>(.+?)</WindowsTargetPlatformVersion>' |
        Select-Object -First 1
    if ($sdk) {
        $sdkVersion = $sdk.Matches[0].Groups[1].Value
        $sdkRoot = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots').KitsRoot10
        foreach ($header in @('mfapi.h', 'd3d11.h', 'd3d11_4.h')) {
            $path = Join-Path $sdkRoot "Include\$sdkVersion\um\$header"
            "SDK header $path; exists=$(Test-Path $path)" | Add-Content "$evidence\provenance.log"
        }
    }
    $track = Get-ChildItem "$build\modules\world" -Recurse -Filter 'CL.read.1.tlog' -File
    foreach ($tlog in $track) {
        Select-String -Path $tlog.FullName -Pattern '\\(?:DXVA(?:2API)?|MFAPI|D3D11(?:_4)?)\.H$' |
            ForEach-Object Line | Sort-Object -Unique | Add-Content "$evidence\sdk-headers-$arm.log"
    }
}
$results | ConvertTo-Json -Depth 4 | Set-Content "$evidence\results.json"
Invoke-Checked python @("$PSScriptRoot\pr31771-msmf-diagnostics.py", $evidence, $workspace)
