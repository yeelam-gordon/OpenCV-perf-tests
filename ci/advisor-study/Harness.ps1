#requires -Version 7.2
if (-not ('OpenCvAdvisorExperiment.OwnedCommand' -as [type])) {
    Add-Type -Path (Join-Path $PSScriptRoot 'OwnedCommand.cs')
}

function Get-ExperimentResources {
    $os = Get-CimInstance Win32_OperatingSystem
    [pscustomobject]@{
        free_physical_mib = [math]::Round($os.FreePhysicalMemory / 1024)
        free_virtual_mib = [math]::Round($os.FreeVirtualMemory / 1024)
        total_virtual_mib = [math]::Round($os.TotalVirtualMemorySize / 1024)
        disks = @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' |
            Select-Object DeviceID, @{n='free_gib';e={[math]::Round($_.FreeSpace / 1GB, 2)}})
    }
}

function Invoke-Logged {
    param([string]$File, [string[]]$Arguments, [string]$Prefix, [int]$TimeoutSeconds = 3300)
    $command = [OpenCvAdvisorExperiment.OwnedCommand]::FormatCommand($File, $Arguments)
    $command | Set-Content "$Prefix.command.txt"
    Write-Host "Executing: $command"
    $before = Get-ExperimentResources
    $native = [OpenCvAdvisorExperiment.OwnedCommand]::Run(
        $File, $Arguments, "$Prefix.stdout.txt", "$Prefix.stderr.txt", (Get-Location).Path, $TimeoutSeconds)
    if($env:MSVC_STUDY_VERIFY_CLEANUP -eq '1'){
        $remaining=@(foreach($pidOwned in $native.ClosedJobProcessIds){
            Get-Process -Id $pidOwned -ErrorAction SilentlyContinue
        })
        if($remaining.Count){throw "Owned descendants survived private-job cleanup: $($remaining.Id -join ',')"}
    }
    $result = [pscustomobject]@{
        command = $command
        exit_code = $native.ExitCode
        exit_code_hex = $native.ExitCodeHex
        seconds = $native.Seconds
        timed_out = $native.TimedOut
        closed_owned_job_pids = $native.ClosedJobProcessIds
        resources_before = $before
        resources_after = Get-ExperimentResources
    }
    if($env:MSVC_STUDY_VERIFY_CLEANUP -eq '1'){
        $result | Add-Member owned_descendants_verified_exited $true
    }
    $result | ConvertTo-Json -Depth 8 | Set-Content "$Prefix.result.json"
    Write-Host ('COMMAND_RESULT ' + ($result | ConvertTo-Json -Depth 8 -Compress))
    Get-Content "$Prefix.stdout.txt" -Tail 12 | ForEach-Object { Write-Host $_ }
    Get-Content "$Prefix.stderr.txt" -Tail 30 | ForEach-Object { Write-Host $_ }
    if ($result.exit_code -ne 0) {
        Select-String -Path "$Prefix.stdout.txt","$Prefix.stderr.txt" `
            -Pattern '(?i)\b(?:fatal error|error\s+(?:C|D|LNK|MSB)\d+|error:|exception|out of memory|internal compiler error)' |
            Select-Object -First 80 | ForEach-Object { Write-Host ('FAILURE_DIAGNOSTIC ' + $_.Line) }
    }
    $result
}

function Get-ExperimentOutcome {
    param([object[]]$Observations)
    if ($Observations.Count -ne 10) { return 'incomplete' }
    if (@($Observations | Where-Object status -EQ 'skipped_baseline_gate').Count) { return 'baseline_gate_failed' }
    if (@($Observations | Where-Object { $_.status -notin @('succeeded','unsupported') }).Count) {
        return 'completed_with_failures'
    }
    'completed'
}

function Select-CompatibleCompiler {
    param([object[]]$Inventory)
    $matches = @($Inventory | Where-Object {
        $_.toolset_directory -match '^14\.44\.\d+$' -and
        $_.compiler_file_version -match '^19\.44\.' -and $_.machine -eq 'ARM64'
    } | Sort-Object { [version]$_.toolset_directory } -Descending)
    if ($matches.Count -eq 0) { throw 'No already-installed native ARM64 v143 / MSVC 19.44 compiler was evidenced; no workload build is permitted.' }
    $matches[0]
}

function Get-InstalledCompilerInventory {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    $instances = @(& $vswhere -products '*' -version '[18.0,19.0)' -format json | ConvertFrom-Json)
    if ($LASTEXITCODE -ne 0) { throw 'Installed Visual Studio inventory failed.' }
    foreach ($instance in $instances) {
        $tools = Join-Path $instance.installationPath 'VC\Tools\MSVC'
        if (-not (Test-Path $tools)) { continue }
        foreach ($directory in Get-ChildItem $tools -Directory) {
            $compiler = Join-Path $directory.FullName 'bin\Hostarm64\arm64\cl.exe'
            $version = $null
            $machine = 'unavailable'
            if (Test-Path $compiler) {
                $version = (Get-Item $compiler).VersionInfo.FileVersion
                $stream = [IO.File]::OpenRead($compiler)
                $reader = [IO.BinaryReader]::new($stream)
                try {
                    $stream.Position = 0x3c
                    $offset = $reader.ReadInt32()
                    $stream.Position = $offset + 4
                    $machine = if ($reader.ReadUInt16() -eq 0xaa64) { 'ARM64' } else { 'not-ARM64' }
                } finally { $reader.Dispose() }
            }
            [pscustomobject]@{
                visual_studio_instance = $instance.installationPath
                visual_studio_version = $instance.installationVersion
                toolset_directory = $directory.Name
                compiler_path = $compiler
                compiler_file_version = $version
                machine = $machine
                cmake_toolset = 'v143,version=' + $directory.Name
            }
        }
    }
}

function Add-BaselineGateSkips {
    param($Study)
    if ($Study.observations.Count -ne 1 -or $Study.observations[0].case -ne 'ci' -or
        $Study.observations[0].status -eq 'succeeded') { throw 'Baseline gate can only abort after the failed first CI-default observation.' }
    $Study.baseline_gate = 'failed; remaining nine observations skipped without configuring or building'
    $counts = @{ci=1}
    for ($index = 1; $index -lt $Study.predeclared_order.Count; $index++) {
        $case = $Study.predeclared_order[$index]
        if (-not $counts.ContainsKey($case)) { $counts[$case] = 0 }
        $counts[$case]++
        $Study.observations += [ordered]@{
            id = '{0:D2}-{1}-{2}' -f ($index + 1), $case, $counts[$case]
            case = $case
            status = 'skipped_baseline_gate'
            reason = "First CI-default observation did not pass: $($Study.observations[0].status)"
        }
    }
}
