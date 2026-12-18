param(
    [Parameter(Mandatory)][ValidateSet('legacy', 'first-class')][string]$Mode,
    [ValidateSet('both', 'base', 'head')][string]$ArmSelection = 'both'
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
if ($env:HOSTING -ne 'github-hosted' -or $env:RUNNER_ARCH -ne 'X64' -or $env:OS -ne 'Windows_NT') {
    throw 'Only GitHub-hosted Windows x64 runners are permitted.'
}

$base = '7c255ac05dcf30a2ede420326bf67a0710614802'
$head = '1ff4ef0e3a9e427fd425282ec13dffd410ce4c3b'
$contrib = '0a2b6ca6e8a1f8a40a6a6af0387635bb8e03c4e5'
$root = Join-Path (Get-Location) '.cuda-world'
$evidence = Join-Path $root 'evidence'
if (Test-Path $root) { throw "Expected a fresh runner workspace: $root" }
New-Item $evidence -ItemType Directory -Force | Out-Null
$commandLog = Join-Path $evidence 'commands.txt'
$toolLog = Join-Path $evidence 'toolchain.txt'
@(
    "mode=$Mode"
    "arm=$ArmSelection"
    "base=$base"
    "head=$head"
    "contrib=$contrib"
    "workflow=$env:GITHUB_SHA"
    "run=$env:GITHUB_RUN_ID/$env:GITHUB_RUN_ATTEMPT"
    "host=$env:HOSTING arch=$env:RUNNER_ARCH image=$env:ImageOS version=$env:ImageVersion"
    'NVIDIA CUDA 12.9 Update 1, SM 86 only; no driver installation'
) | Set-Content $toolLog

function Invoke-Logged([string]$Log, [string]$Program, [string[]]$Arguments, [switch]$Quiet) {
    $display = "$Program " + (($Arguments | ForEach-Object { '"' + $_ + '"' }) -join ' ')
    Add-Content $commandLog $display
    Write-Host $display
    if ($Quiet) {
        & $Program @Arguments *> $Log
    } else {
        & $Program @Arguments 2>&1 | Tee-Object -FilePath $Log | Out-Host
    }
    if ($LASTEXITCODE -ne 0) {
        if ($Quiet) {
            Select-String -Path $Log -Pattern 'error [A-Z]+\d+|fatal error|error :' | Select-Object -Last 25 | Out-Host
            Get-Content $Log -Tail 35 | Out-Host
        }
        throw "Exit $LASTEXITCODE from $Program. See $(Split-Path $Log -Leaf)."
    }
}

function Get-Source([string]$Repo, [string]$Sha, [string]$Path) {
    $logs = Join-Path $evidence (Split-Path $Path -Leaf)
    New-Item $logs -ItemType Directory | Out-Null
    Invoke-Logged "$logs\init.txt" git @('init', '--quiet', $Path)
    Invoke-Logged "$logs\fetch.txt" git @('-C', $Path, '-c', 'advice.detachedHead=false', 'fetch', '--depth=1', "https://github.com/$Repo.git", $Sha)
    Invoke-Logged "$logs\checkout.txt" git @('-C', $Path, 'checkout', '--quiet', '--detach', 'FETCH_HEAD')
    $actual = git -C $Path rev-parse HEAD
    if ($LASTEXITCODE -ne 0 -or $actual -cne $Sha) { throw "Unexpected source revision for $Repo`: $actual" }
    git -C $Path show -s --format='%H %cI %s' | Tee-Object -FilePath "$logs\revision.txt" | Out-Host
}

Invoke-Logged "$evidence\cmake-version.txt" cmake @('--version')
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$vs = & $vswhere -latest -products '*' -version '[17.0,18.0)' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if ($LASTEXITCODE -ne 0 -or !$vs) { throw 'No VS 2022 native x64 toolchain.' }
$msvc = Get-ChildItem "$vs\VC\Tools\MSVC" -Directory | Where-Object Name -Like '14.4*' |
    Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1
if (!$msvc) { throw 'Expected MSVC 14.4x on the VS 2022 image.' }
$hostBin = Join-Path $msvc.FullName 'bin\Hostx64\x64'
$dumpbin = Join-Path $hostBin 'dumpbin.exe'
if (!(Test-Path $dumpbin)) { throw "Missing x64 dumpbin: $dumpbin" }
$msvcFileVersion = (Get-Item "$hostBin\cl.exe").VersionInfo.FileVersion
Add-Content $toolLog "VS=$vs MSVC=$($msvc.Name) cl=$msvcFileVersion"
$toolset = "v143,host=x64,version=$($msvc.Name)"

$cuda = Join-Path $root 'toolkit'
$preinstalled = "${env:ProgramFiles}\NVIDIA GPU Computing Toolkit\CUDA\v12.9"
$integration = 'extras\visual_studio_integration\MSBuildExtensions'
if ((Test-Path "$preinstalled\bin\nvcc.exe") -and (Test-Path "$preinstalled\$integration\CUDA 12.9.targets") -and
    (Test-Path "$preinstalled\include\npp.h") -and ((& "$preinstalled\bin\nvcc.exe" --version | Out-String) -match 'V12\.9\.86')) {
    $cuda = $preinstalled
    Add-Content $toolLog "Using preinstalled CUDA at $cuda"
} else {
    $packages = @(
        'cuda_cccl/windows-x86_64/cuda_cccl-windows-x86_64-12.9.27-archive.zip 17aaa7c6b8f94a417d8f3261780b7e34b9cbdfab7513bce86768623b06aa28b5'
        'cuda_cudart/windows-x86_64/cuda_cudart-windows-x86_64-12.9.79-archive.zip 179e9c43b0735ffe67207b3da556eb5a0c50f3047961882b7657d3b822d34ef8'
        'cuda_nvcc/windows-x86_64/cuda_nvcc-windows-x86_64-12.9.86-archive.zip 227b109663b5e57d2718bcabb24a4ba0d9d4e52d958e327dc476f7c28691be85'
        'libnpp/windows-x86_64/libnpp-windows-x86_64-12.4.1.87-archive.zip cfcfbf59e4e5ce71113c058bd4eba3dd56e4db080932146d4047c0d44b4a558e'
        'visual_studio_integration/windows-x86_64/visual_studio_integration-windows-x86_64-12.9.79-archive.zip d5b6514866395f52f04107da1aa523954f8dc76daf18a9f8699c3d564f294449'
    )
    $downloads = Join-Path $root 'pkg'
    New-Item $downloads, $cuda -ItemType Directory | Out-Null
    foreach ($package in $packages) {
        $relative, $expected = $package -split ' '
        $archive = Join-Path $downloads ($relative.Split('/')[-1])
        $url = "https://developer.download.nvidia.com/compute/cuda/redist/$relative"
        $name = $relative.Split('/')[0]
        Invoke-Logged "$evidence\download-$name.txt" curl.exe @('--fail', '--location', '--retry', '3', '--silent', '--show-error', '--output', $archive, $url)
        $sha = (Get-FileHash $archive -Algorithm SHA256).Hash
        if ($sha -ine $expected) { throw "CUDA package hash mismatch: $relative" }
        Add-Content $toolLog "verified $sha $url"
        Invoke-Logged "$evidence\extract-$name.txt" tar.exe @('-xf', $archive, '-C', $downloads)
        $payload = Join-Path $downloads ([IO.Path]::GetFileNameWithoutExtension($archive))
        if ($name -eq 'visual_studio_integration') {
            $destination = Join-Path $cuda $integration
            New-Item $destination -ItemType Directory -Force | Out-Null
            $props = Get-ChildItem $payload -Filter 'CUDA 12.9.props' -Recurse | Select-Object -First 1
            if (!$props) { throw 'NVIDIA archive has no CUDA 12.9 MSBuild integration.' }
            Copy-Item "$($props.DirectoryName)\*" $destination -Recurse -Force
        } else {
            Get-ChildItem $payload -Directory | Copy-Item -Destination $cuda -Recurse -Force
        }
    }
    # Redistributables may use lib rather than the toolkit installer's lib\x64.
    $flatLibs = @(Get-ChildItem "$cuda\lib" -Filter '*.lib' -File)
    if ($flatLibs.Count) {
        New-Item "$cuda\lib\x64" -ItemType Directory -Force | Out-Null
        $flatLibs | Copy-Item -Destination "$cuda\lib\x64" -Force
    }
}

$nvcc = Join-Path $cuda 'bin\nvcc.exe'
$env:CUDA_PATH = $cuda
$env:CUDA_PATH_V12_9 = $cuda
$env:PATH = "$cuda\bin;$hostBin;$env:PATH"
Invoke-Logged "$evidence\nvcc-version.txt" $nvcc @('--version')
if ((Get-Content "$evidence\nvcc-version.txt" -Raw) -notmatch 'V12\.9\.86') { throw 'Unexpected NVCC version.' }

$sourceContrib = Join-Path $root 'contrib'
Get-Source 'opencv/opencv_contrib' $contrib $sourceContrib
$firstClass = if ($Mode -eq 'first-class') { 'ON' } else { 'OFF' }
$generator = @('-G', 'Visual Studio 17 2022', '-A', 'x64', '-T', "$toolset,cuda=$cuda")
if ($Mode -eq 'legacy') { $generator[-1] = $toolset }
$settings = @(
    "-DOPENCV_EXTRA_MODULES_PATH:PATH=$sourceContrib\modules"
    '-DBUILD_LIST=core,imgproc,cudev,cudaarithm,cudaimgproc,world'
    '-DBUILD_opencv_world=ON', '-DBUILD_SHARED_LIBS=ON', '-DWITH_CUDA=ON'
    "-DENABLE_CUDA_FIRST_CLASS_LANGUAGE=$firstClass", '-DCUDA_ARCH_BIN=8.6', '-DCUDA_ARCH_PTX='
    '-DCMAKE_CUDA_ARCHITECTURES=86-real', "-DCUDA_TOOLKIT_ROOT_DIR:PATH=$cuda", "-DCUDAToolkit_ROOT:PATH=$cuda"
    # Do not let optional generic ASM detection load CMake's MinGW platform on the hosted MSVC image.
    '-DCMAKE_ASM_COMPILER:FILEPATH=NOTFOUND'
    '-DCUDA_VERBOSE_BUILD=ON', '-DOPENCV_ACCEL_AOT=ON'
    '-DWITH_CUBLAS=OFF', '-DWITH_CUFFT=OFF', '-DWITH_CUDNN=OFF', '-DWITH_CUDNNJIT=OFF'
    '-DWITH_NVCUVID=OFF', '-DWITH_NVCUVENC=OFF', '-DWITH_IPP=OFF', '-DWITH_ITT=OFF', '-DWITH_OPENCL=OFF'
    '-DBUILD_TESTS=OFF', '-DBUILD_PERF_TESTS=OFF', '-DBUILD_EXAMPLES=OFF', '-DBUILD_opencv_apps=OFF'
    '-DBUILD_JAVA=OFF', '-DBUILD_opencv_python3=OFF'
)

function Test-Arm([string]$Arm, [string]$Sha) {
    $source = Join-Path $root $Arm
    $build = Join-Path $root "$Arm-b"
    $install = Join-Path $root "$Arm-i"
    $probe = Join-Path $root "$Arm-probe"
    $logs = Join-Path $evidence "$Arm-proof"
    New-Item $logs -ItemType Directory | Out-Null
    $repo = if ($Arm -eq 'base') { 'opencv/opencv' } else { 'yeelam-gordon/opencv' }
    Get-Source $repo $Sha $source
    Invoke-Logged "$logs\configure.txt" cmake (@('-S', $source, '-B', $build) + $generator + $settings + "-DCMAKE_INSTALL_PREFIX:PATH=$install")
    Copy-Item "$build\CMakeCache.txt", "$build\cvconfig.h", "$build\opencv2\opencv_modules.hpp" $logs
    $config = Get-Content "$logs\cvconfig.h" -Raw
    $cache = Get-Content "$logs\CMakeCache.txt" -Raw
    $modules = Get-Content "$logs\opencv_modules.hpp" -Raw
    if ($cache -notmatch '(?m)^WITH_CUDA:BOOL=ON\s*$' -or $config -notmatch '(?m)^#define HAVE_CUDA\b' -or
        $cache -notmatch "(?m)^ENABLE_CUDA_FIRST_CLASS_LANGUAGE:BOOL=$firstClass\s*$") {
        throw "$Arm did not configure the requested CUDA mode with HAVE_CUDA."
    }
    foreach ($module in @('CORE', 'IMGPROC', 'CUDAARITHM', 'CUDAIMGPROC', 'CUDEV', 'WORLD')) {
        if ($modules -notmatch "(?m)^#define HAVE_OPENCV_$module\b") { throw "$Arm missing configured module $module" }
    }
    $worldProject = Get-ChildItem $build -Recurse -Filter 'opencv_world.vcxproj' | Select-Object -First 1
    if (!$worldProject) { throw "$Arm missing generated world project." }
    Copy-Item $worldProject.FullName $logs

    Invoke-Logged "$logs\build.txt" cmake @('--build', $build, '--config', 'Release', '--target', 'opencv_world', '--parallel', '2', '--', '/v:diag') -Quiet
    $diag = Join-Path $logs 'build.txt'
    $nvccCommands = @(Select-String -Path $diag -Pattern '(?i)\bnvcc(?:\.exe)?[" ]+(?=.*(?:--compile|\s-c)(?:\s|$))(?=.*\.cu(?:["\s]|$))' |
        ForEach-Object Line | Sort-Object -Unique)
    $nvccCommands | Set-Content "$logs\nvcc-commands.txt"
    $cudaObjects = @(Get-ChildItem $build -Recurse -File -Filter '*.obj' | Where-Object Name -Match '\.cu\.obj$|^gpu_mat\.obj$')
    $cudaObjects | Select-Object FullName, Length | Out-String -Width 280 | Set-Content "$logs\cuda-objects.txt"
    $tlogs = @(Get-ChildItem $worldProject.DirectoryName -Recurse -File -Filter 'CL.command*.tlog' |
        Where-Object FullName -Match 'opencv_world\.tlog')
    $cl = ($tlogs | Get-Content -Raw) -join "`n"
    $cl | Set-Content "$logs\world-cl-commands.txt"
    $pch = @(Get-ChildItem $build -Recurse -File -Filter 'cmake_pch*' |
        Where-Object { $_.Extension -in '.pch', '.gch' -and $_.Length -gt 0 })
    $pch | Select-Object FullName, Length | Out-String -Width 280 | Set-Content "$logs\pch-files.txt"

    Invoke-Logged "$logs\install.txt" cmake @('--install', $build, '--config', 'Release')
    $dll = @(Get-ChildItem $install -Recurse -File -Filter '*opencv_world*.dll')
    if ($dll.Count -ne 1) { throw "$Arm expected one installed world DLL." }
    Invoke-Logged "$logs\world-exports.txt" $dumpbin @('/exports', $dll[0].FullName) -Quiet
    Invoke-Logged "$logs\consumer-configure.txt" cmake (@('-S', "$PSScriptRoot\consumer", '-B', $probe) + $generator +
        @("-DWORLD_INSTALL:PATH=$install", "-DCUDA_TOOLKIT_ROOT_DIR:PATH=$cuda", "-DCUDAToolkit_ROOT:PATH=$cuda"))
    Invoke-Logged "$logs\consumer-build.txt" cmake @('--build', $probe, '--config', 'Release', '--', '/v:diag') -Quiet
    Invoke-Logged "$logs\consumer-imports.txt" $dumpbin @('/imports', "$probe\Release\cuda_world_consumer.exe") -Quiet
    foreach ($symbol in @('\?defaultAllocator@GpuMat@cuda@cv@@', '\?cvtColor@cuda@cv@@')) {
        if (!(Select-String -Path "$logs\world-exports.txt" -Pattern $symbol) -or
            !(Select-String -Path "$logs\consumer-imports.txt" -Pattern $symbol)) {
            throw "$Arm missing verified world export and consumer import: $symbol"
        }
    }
    "$Mode / $Arm / $Sha : installed world and consumer imports verified" |
        Tee-Object -FilePath "$logs\linked.txt" | Out-Host
    if (!($nvccCommands -match 'gpu_mat\.cu') -or !($nvccCommands -match 'cudaarithm[\\/]src[\\/]cuda[\\/][^"]*?\.cu(?:["\s]|$)') -or
        !($nvccCommands -match 'cudaimgproc[\\/]src[\\/]cuda[\\/][^"]*?\.cu(?:["\s]|$)') -or
        !($nvccCommands -match 'sm_86') -or ($nvccCommands -match 'cmake_pch|(?:^|\s)[/-]Y[cu]')) {
        throw "$Arm NVCC commands lack expected sources/SM86 or contain PCH options."
    }
    if (!($cudaObjects.Name -match '^(?:cuda_compile_\d+_generated_)?gpu_mat(?:\.cu)?\.obj$')) { throw "$Arm missing CUDA gpu_mat object." }
    if (!$tlogs.Count) { throw "$Arm missing actual world C++ command tlogs." }
    if ($Arm -eq 'head') {
        if (!$pch.Count -or $cl -notmatch '(?im)^[^\r\n]*/Yc[^\r\n]*cmake_pch' -or
            $cl -notmatch '(?im)^\^[^\r\n]*\\modules\\core\\src\\[^\r\n]*\.CPP[^\r\n]*\r?\n[^\r\n]*/Yu[^\r\n]*cmake_pch') {
            throw 'PR head did not create its PCH and use it in a real core C++ compilation.'
        }
    } elseif ($pch.Count -or $cl -match '(?i)cmake_pch|(?:^|\s)/Y[cu]') {
        throw 'Unexpected PCH in base world commands or output.'
    }
    "$Mode / $Arm / $Sha : PASS (world DLL, NVCC objects, installed consumer imports, PCH contrast)" |
        Tee-Object -FilePath "$logs\pass.txt" | Out-Host
}

$failures = @()
$arms = if ($ArmSelection -eq 'both') { @('base', 'head') } else { @($ArmSelection) }
foreach ($arm in $arms) {
    try {
        $sha = if ($arm -eq 'base') { $base } else { $head }
        Test-Arm $arm $sha
    } catch {
        $failures += "$arm`: $_"
        $_ | Out-String | Add-Content "$evidence\failures.txt"
        Write-Host "::error::$arm failed: $_"
    }
}
if ($failures.Count) { throw ($failures -join "`n") }
