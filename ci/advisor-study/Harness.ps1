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
    if (@($Observations | Where-Object { $_.status -notin @('succeeded','unsupported') }).Count) {
        return 'completed_with_failures'
    }
    'completed'
}
