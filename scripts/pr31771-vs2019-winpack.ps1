$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

function Invoke-Checked {
    param([string] $Program, [string[]] $Arguments)
    Write-Host "$Program $($Arguments -join ' ')"
    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Program exited with $LASTEXITCODE" }
}

$base = '1ff4ef0e3a9e427fd425282ec13dffd410ce4c3b'
$upstream = '7c255ac05dcf30a2ede420326bf67a0710614802'
$candidateTree = '840ff743dec3cad1689d60fde591db17d42cdf70'
$workspace = $env:GITHUB_WORKSPACE
$evidence = Join-Path $workspace 'evidence'
New-Item $evidence -ItemType Directory | Out-Null
Write-Host "Runner $env:RUNNER_OS/$env:RUNNER_ARCH, image $env:ImageOS $env:ImageVersion; $([Environment]::ProcessorCount) logical CPUs"
[System.IO.DriveInfo]::GetDrives() | Where-Object DriveType -eq Fixed |
    Select-Object Name, AvailableFreeSpace | Format-Table
if ($env:RUNNER_ARCH -ne 'X64' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted') {
    throw 'Expected a standard GitHub-hosted Windows x64 VM'
}

$vsWhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = 'C:\VS2019-BuildTools'
$url = 'https://download.visualstudio.microsoft.com/download/pr/496dcd09-a6c2-40f0-8750-230962bbf78c/76949287eb79c05eae86ec44656f442dbddb52d85fdeaa67a414b24632022cf1/vs_BuildTools.exe'
$exe = Join-Path $env:RUNNER_TEMP 'vs2019-16.11.65-BuildTools.exe'
Invoke-WebRequest -Uri $url -OutFile $exe
$signature = Get-AuthenticodeSignature $exe
if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'CN=Microsoft Corporation(?:,|$)') {
    throw 'Microsoft Build Tools installer signature is not valid'
}
$installerHash = Get-FileHash $exe
$installerHash | Format-List
if ($installerHash.Hash -ne '76949287eb79c05eae86ec44656f442dbddb52d85fdeaa67a414b24632022cf1') {
    throw 'Pinned Build Tools installer SHA256 mismatch'
}
$installer = Start-Process $exe -ArgumentList @(
    '--quiet', '--wait', '--norestart', '--nocache', '--installPath', $vs,
    '--add', 'Microsoft.VisualStudio.Workload.VCTools',
    '--add', 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64',
    '--add', 'Microsoft.VisualStudio.Component.Windows10SDK.19041'
) -Wait -PassThru
Write-Host "VS2019 Build Tools installer exit code: $($installer.ExitCode)"
if ($installer.ExitCode -notin @(0,3010)) { throw 'VS2019 Build Tools installation failed' }

$instances = @(Invoke-Checked $vsWhere @('-products', 'Microsoft.VisualStudio.Product.BuildTools',
    '-version', '[16.0,17.0)', '-requires', 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64',
    '-format', 'json') | ConvertFrom-Json)
$instance = $instances | Where-Object installationPath -eq $vs
if (-not $instance -or $instance.installationVersion -ne '16.11.38010.14') {
    throw 'Pinned VS 2019 16.11.65 C++ Build Tools instance was not registered'
}
$instance | Select-Object productId, installationPath, installationVersion | Format-List
Invoke-Checked "$vs\MSBuild\Current\Bin\MSBuild.exe" @('-version')
Invoke-Checked cmake @('--version')

$src = Join-Path $workspace 'opencv'
Invoke-Checked git @('init', '--quiet', $src)
Invoke-Checked git @('-C', $src, 'config', 'core.autocrlf', 'false')
Invoke-Checked git @('-C', $src, 'fetch', '--depth=1', 'https://github.com/opencv/opencv.git', $base)
Invoke-Checked git @('-C', $src, 'checkout', '--detach', 'FETCH_HEAD')
if ((Invoke-Checked git @('-C', $src, 'rev-parse', 'HEAD')) -ne $base) { throw 'Source base mismatch' }
$patch = Join-Path $workspace 'patches/0001-world-align-MSVC-PCH-with-OpenCV-support-and-reporti.patch'
Invoke-Checked git @('-C', $src, 'apply', '--index', $patch)
if ((Invoke-Checked git @('-C', $src, 'write-tree')) -ne $candidateTree) { throw 'Candidate tree mismatch' }
Write-Host "OpenCV c91b6ad8202f5c08437adb20c558f06a1e70e4b9 reproduced: $candidateTree"

# Shared x64 C++ Release portion of opencv/ci-gha-workflow at 580aea7fee01.
# Use a fresh download cache and preserve the package flags; no external bindings/SFX.
$build = Join-Path $workspace 'build-release'
$install = Join-Path $workspace 'install'
$generator = @('-G', 'Visual Studio 16 2019', '-A', 'x64',
    "-DCMAKE_GENERATOR_INSTANCE=$vs,version=$($instance.installationVersion)")
$options = @(
    "-DOPENCV_DOWNLOAD_PATH=$workspace/download-cache", '-DOPENCV_PYTHON_INSTALL_PATH=python',
    "-DCMAKE_INSTALL_PREFIX=$install", '-DBUILD_SHARED_LIBS=ON', '-DBUILD_PERF_TESTS=OFF',
    '-DBUILD_TESTS=OFF', '-DBUILD_EXAMPLES=OFF', '-DINSTALL_PDB=ON',
    '-DINSTALL_PDB_COMPONENT_EXCLUDE_FROM_ALL=OFF', '-DCPU_BASELINE=SSE3',
    "-DOPENCV_INSTALL_DATA_DIR_RELATIVE=$($src.Replace('\', '/'))", '-DWITH_LAPACK=OFF',
    '-DVIDEOIO_PLUGIN_LIST=all', '-DINSTALL_CREATE_DISTRIB=ON', '-DBUILD_DOCS=OFF',
    '-DOPENCV_GENERATE_SETUPVARS=ON', '-DWITH_OPENCL=ON',
    '-DBUILD_opencv_python3=OFF', '-DBUILD_opencv_python2=OFF', '-DWITH_TBB=OFF',
    '-DWITH_CUDA=OFF', '-DBUILD_opencv_java=OFF'
)
$pchStatus = 'Precompiled headers:\s+'
$configure = @(Invoke-Checked cmake (@('-S', $src, '-B', $build) + $generator + $options + '-DENABLE_PRECOMPILED_HEADERS=ON'))
$configure | Write-Host
$configure | Set-Content "$evidence/configure-on.log"
if (-not ($configure -match "${pchStatus}YES\s*$")) { throw 'PCH is not reported ON' }
$cache = Get-Content "$build/CMakeCache.txt"
Copy-Item "$build/CMakeCache.txt" "$evidence/CMakeCache-on.txt"
foreach ($pattern in @(
    '^CMAKE_GENERATOR:INTERNAL=Visual Studio 16 2019$', '^CMAKE_GENERATOR_PLATFORM:INTERNAL=x64$',
    '^CMAKE_GENERATOR_INSTANCE:[^=]+=C:[/\\]VS2019-BuildTools(?:,version=16\.11\.38010\.14)?$',
    '^BUILD_opencv_world:[^=]+=ON$', '^INSTALL_CREATE_DISTRIB:BOOL=ON$', '^BUILD_SHARED_LIBS:BOOL=ON$',
    '^ENABLE_PRECOMPILED_HEADERS:BOOL=ON$'
)) {
    if (-not ($cache -match $pattern)) {
        $cache -match '^(?:CMAKE_GENERATOR|BUILD_opencv_world|INSTALL_CREATE_DISTRIB|BUILD_SHARED_LIBS|ENABLE_PRECOMPILED_HEADERS)' | Write-Host
        throw "Configure cache missing $pattern"
    }
}
$compilerInfo = Get-ChildItem "$build/CMakeFiles" -Filter CMakeCXXCompiler.cmake -Recurse | Select-Object -First 1
$compiler = Get-Content $compilerInfo.FullName
$compiler | Select-String 'set\(CMAKE_CXX_COMPILER(_ID|_VERSION)? ' | Write-Host
if (-not ($compiler -match 'set\(CMAKE_CXX_COMPILER "C:[/\\]VS2019-BuildTools[/\\]VC[/\\].*[/\\]cl\.exe"\)') -or
    -not ($compiler -match 'set\(CMAKE_CXX_COMPILER_ID "MSVC"\)') -or
    -not ($compiler -match 'set\(CMAKE_CXX_COMPILER_VERSION "19\.29\.')) { throw 'Unexpected compiler instance' }
Copy-Item $compilerInfo.FullName "$evidence/CMakeCXXCompiler.cmake"

$jobs = [Environment]::ProcessorCount
$timings = Join-Path $evidence 'timing.csv'
function Invoke-ReleaseInstall {
    param([string] $Label, [string] $BuildDir, [string] $Log)
    if (Get-ChildItem $BuildDir -Recurse -File -Include '*.obj','*.pch','opencv_world*.dll' |
        Where-Object FullName -NotMatch '[\\/]CMakeFiles[\\/]' | Select-Object -First 1) {
        throw "Preexisting compile output before arm $Label"
    }
    Invoke-Checked cmake @('--build', $BuildDir, '--config', 'Release', '--target',
        'gen_opencv_python_source', '--', "/maxcpucount:$jobs", '/verbosity:minimal')
    $timer = [System.Diagnostics.Stopwatch]::StartNew()
    Invoke-Checked cmake @('--build', $BuildDir, '--config', 'Release', '--target', 'INSTALL',
        '--', "/maxcpucount:$jobs", '/verbosity:minimal',
        "/fileloggerparameters:LogFile=$Log;Verbosity=diagnostic;Encoding=UTF-8")
    $timer.Stop()
    $row = [pscustomobject]@{arm=$Label; releaseInstallSeconds=[Math]::Round($timer.Elapsed.TotalSeconds, 3)}
    $row | Export-Csv -NoTypeInformation -Append $timings
    Write-Host "$Label Release INSTALL seconds: $($row.releaseInstallSeconds)"
}

$buildLog = Join-Path $evidence 'msbuild-release-install.log'
Invoke-ReleaseInstall 'revised-core-only' $build $buildLog

$commands = @(Select-String -Path $buildLog -Pattern '[/\\]cl\.exe(?:\s|")' | ForEach-Object Line)
$creates = @($commands -match '/Yc.*cmake_pch' -match 'cmake_pch\.cxx(?:\s|"|$)')
$uses = @($commands -match '/Yu.*cmake_pch' -match 'system\.cpp(?:\s|"|$)')
$dispatch = @($commands -match 'mathfuncs_core\.avx2\.cpp(?:\s|"|$)' -match '/arch:AVX2')
if (-not $creates.Count -or -not $uses.Count -or -not $dispatch.Count -or
    ($dispatch -match '(?i)(?:^|\s)[/-]Y[cu]|cmake_pch')) {
    throw 'Missing executed /Yc, /Yu, or AVX2-without-world-PCH command evidence'
}
($creates + $uses + $dispatch) | Set-Content "$evidence/compiler-commands.log"
($creates + $uses + $dispatch) | Write-Host

$consumerError = $null
$originalPath = $env:PATH
try {
    $dll = @(Get-ChildItem "$install/x64/vc16/bin" -File -Filter '*opencv_world*.dll' |
        Where-Object Name -Match '^(?:lib)?opencv_world\d+\.dll$')
    if ($dll.Count -ne 1) { throw 'Shared Release opencv_world DLL missing from x64/vc16 package' }
    Write-Host "Installed shared Release world: $($dll[0].FullName)"
    $consumerSource = Join-Path $workspace 'consumer'
    $consumerBuild = Join-Path $workspace 'consumer-build'
    New-Item $consumerSource -ItemType Directory | Out-Null
    @'
cmake_minimum_required(VERSION 3.16)
project(installed_world_consumer LANGUAGES CXX)
find_package(OpenCV CONFIG REQUIRED COMPONENTS core)
add_executable(world_info main.cpp)
target_link_libraries(world_info PRIVATE ${OpenCV_LIBS})
'@ | Set-Content "$consumerSource/CMakeLists.txt"
    @'
#include <iostream>
#include <opencv2/core.hpp>
int main() {
    const cv::Mat sample = cv::Mat::ones(2, 2, CV_8U);
    std::cout << cv::getBuildInformation();
    return cv::sum(sample)[0] == 4 ? 0 : 1;
}
'@ | Set-Content "$consumerSource/main.cpp"
    Invoke-Checked cmake (@('-S', $consumerSource, '-B', $consumerBuild, "-DOpenCV_DIR=$install") + $generator)
    Invoke-Checked cmake @('--build', $consumerBuild, '--config', 'Release')
    $env:PATH = "$($dll[0].Directory.FullName);$env:PATH"
    $info = @(Invoke-Checked "$consumerBuild/Release/world_info.exe" @())
    $info | Set-Content "$evidence/installed-consumer-build-information.log"
    if (-not ($info -match "${pchStatus}YES\s*$")) { throw 'Installed consumer did not report PCH ON' }
    Write-Host "Installed consumer passed: $($info -match "${pchStatus}YES\s*$")"
} catch {
    $consumerError = $_
    Write-Warning "Installed consumer verification failed: $_"
} finally {
    $env:PATH = $originalPath
}

# Additional fresh builds only after the priority package/consumer proof.
# Same source directory avoids include path length differences. The download
# cache and OS cache may be warm; no object or PCH files are shared.
foreach ($arm in @(
    @{Name='upstream-no-world-pch'; Commit=$upstream; Pch=$false},
    @{Name='current-stl-and-core'; Commit=$base; Pch=$true}
)) {
    Invoke-Checked git @('-C', $src, 'fetch', '--depth=1', 'https://github.com/opencv/opencv.git', $arm.Commit)
    Invoke-Checked git @('-C', $src, 'checkout', '--detach', '--force', $arm.Commit)
    if ((Invoke-Checked git @('-C', $src, 'rev-parse', 'HEAD')) -ne $arm.Commit) { throw 'Timing arm revision mismatch' }
    $armDir = Join-Path $workspace "build-$($arm.Name)"
    $armInstall = Join-Path $workspace "install-$($arm.Name)"
    $armOptions = $options -notmatch '^-DCMAKE_INSTALL_PREFIX='
    $armOptions += "-DCMAKE_INSTALL_PREFIX=$armInstall"
    $armConfigure = @(Invoke-Checked cmake (@('-S', $src, '-B', $armDir) + $generator + $armOptions +
        '-DENABLE_PRECOMPILED_HEADERS=ON'))
    $armConfigure | Set-Content "$evidence/configure-$($arm.Name).log"
    Copy-Item "$armDir/CMakeCache.txt" "$evidence/CMakeCache-$($arm.Name).txt"
    $armLog = Join-Path $evidence "msbuild-$($arm.Name).log"
    Invoke-ReleaseInstall $arm.Name $armDir $armLog
    $armPchCommand = Select-String -Path $armLog -Pattern '[/\\]cl\.exe(?:\s|").*/Yc.*cmake_pch.*cmake_pch\.cxx' |
        Where-Object Line -Match 'opencv_world' | Select-Object -First 1
    if ($arm.Pch -ne [bool]$armPchCommand) { throw "Unexpected world PCH command for $($arm.Name)" }
    if ($arm.Pch) {
        $wrapper = Get-ChildItem "$armDir/modules/world" -Recurse -Filter 'cmake_pch.hxx' |
            Select-String -Pattern 'stl_pch\.hpp' | Select-Object -First 1
        if (-not $wrapper) { throw 'Current PR arm did not generate the STL-plus-core wrapper' }
    }
}

# Restore the exact candidate before its configure-only controls.
Invoke-Checked git @('-C', $src, 'checkout', '--detach', '--force', $base)
Invoke-Checked git @('-C', $src, 'apply', '--index', $patch)
if ((Invoke-Checked git @('-C', $src, 'write-tree')) -ne $candidateTree) { throw 'Candidate restore mismatch' }

# Cheap opt-out controls after the primary Release proof, not a second timed build.
foreach ($control in @('preference-off', 'cmake-disable')) {
    $args = if ($control -eq 'preference-off') {
        @('-DENABLE_PRECOMPILED_HEADERS=OFF')
    } else {
        @('-DENABLE_PRECOMPILED_HEADERS=ON', '-DCMAKE_DISABLE_PRECOMPILE_HEADERS=ON')
    }
    $output = @(Invoke-Checked cmake (@('-S', $src, '-B', "$workspace/$control") + $generator + $options + $args))
    $output | Set-Content "$evidence/configure-$control.log"
    if (-not ($output -match "${pchStatus}NO\s*$")) { throw "PCH did not report OFF for $control" }
    Write-Host "${control}: $($output -match "${pchStatus}NO\s*$")"
}
if ($consumerError) { throw $consumerError }
