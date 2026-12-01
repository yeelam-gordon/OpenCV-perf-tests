#requires -Version 7.2
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot 'Harness.ps1')
$scratch = Join-Path $PSScriptRoot ('fixture-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $scratch | Out-Null
$shell = (Get-Process -Id $PID).Path
$assertions = 0
function Assert($Condition, [string]$Message) {
    if (-not $Condition) { throw $Message }
    $script:assertions++
}
try {
    $fixture = Join-Path $scratch 'arguments.ps1'
    'param([string]$Value); [Console]::WriteLine($Value); [Console]::Error.WriteLine("fixture stderr"); exit 7' |
        Set-Content $fixture
    $value = 'C:\space dir\"quoted"\trailing\'
    $result = [OpenCvAdvisorExperiment.OwnedCommand]::Run($shell,
        @('-NoProfile','-File',$fixture,'-Value',$value),
        (Join-Path $scratch 'failure.stdout'), (Join-Path $scratch 'failure.stderr'), $scratch, 60)
    Assert ($result.ExitCode -eq 7) 'Native failure exit code was not retained.'
    Assert ($result.ExitCodeHex -eq '0x00000007') 'Native exit code hex was not retained.'
    Assert (-not $result.TimedOut) 'A normal exit was classified as a timeout.'
    Assert ((Get-Content (Join-Path $scratch 'failure.stdout') -Raw).TrimEnd() -eq $value) 'Argument quoting changed the value.'
    Assert ((Get-Content (Join-Path $scratch 'failure.stderr') -Raw).Contains('fixture stderr')) 'stderr was not captured.'

    $success = [OpenCvAdvisorExperiment.OwnedCommand]::Run($shell, @('-NoProfile','-Command','exit 0'),
        (Join-Path $scratch 'success.stdout'), (Join-Path $scratch 'success.stderr'), $scratch, 60)
    Assert ($success.ExitCode -eq 0) 'Successful process was not recognized.'

    $timeout = [OpenCvAdvisorExperiment.OwnedCommand]::Run($shell, @('-NoProfile','-Command','Start-Sleep -Seconds 60'),
        (Join-Path $scratch 'timeout.stdout'), (Join-Path $scratch 'timeout.stderr'), $scratch, 2)
    Assert $timeout.TimedOut 'Timeout was not enforced.'
    Assert ($timeout.ExitCode -eq 1460) 'Timeout job exit code was not retained.'

    $tree = Join-Path $scratch 'tree.ps1'
    @'
$encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes('Start-Sleep -Seconds 60'))
$child = Start-Process -FilePath (Get-Process -Id $PID).Path -ArgumentList @('-NoProfile','-EncodedCommand',$encoded) -PassThru
[Console]::WriteLine($child.Id)
Start-Sleep -Seconds 1
exit 0
'@ | Set-Content $tree
    $treeResult = [OpenCvAdvisorExperiment.OwnedCommand]::Run($shell, @('-NoProfile','-File',$tree),
        (Join-Path $scratch 'tree.stdout'), (Join-Path $scratch 'tree.stderr'), $scratch, 60)
    Assert ($treeResult.ExitCode -eq 0) 'Parent process did not complete successfully.'
    $childId = [int](Get-Content (Join-Path $scratch 'tree.stdout') -Raw).Trim()
    Start-Sleep -Milliseconds 500
    Assert ($childId -in $treeResult.ClosedJobProcessIds) 'Owned surviving descendant was not reported.'
    Assert (-not (Get-Process -Id $childId -ErrorAction SilentlyContinue)) 'Job close left its descendant running.'
    Assert ([bool](Get-Process -Id $PID -ErrorAction Stop)) 'Caller was affected by owned job cleanup.'

    $rows = @(1..10 | ForEach-Object { @{status='succeeded'} })
    Assert ((Get-ExperimentOutcome $rows) -eq 'completed') 'Successful cohort was not accepted.'
    $rows[3].status = 'build_failed'
    Assert ((Get-ExperimentOutcome $rows) -eq 'completed_with_failures') 'A failed build incorrectly produced successful experiment status.'
    Assert ((Get-ExperimentOutcome @()) -eq 'incomplete') 'An empty cohort incorrectly produced successful experiment status.'
    $rows[3].status = 'unsupported'
    Assert ((Get-ExperimentOutcome $rows) -eq 'completed') 'An explicitly unsupported case incorrectly failed the supported cohort.'

    $resolver = Join-Path $scratch 'resolver.ps1'
    '$report = [pscustomobject]@{ProjectInstances=347}; [pscustomobject]@{Parameters=@("/m:4")}' | Set-Content $resolver
    $captured = & {
        param($Resolver)
        $plan = . $Resolver
        [pscustomobject]@{Plan=$plan;Analysis=$report}
    } $resolver
    Assert ($captured.Plan.Parameters[0] -eq '/m:4' -and $captured.Analysis.ProjectInstances -eq 347) 'Dot-sourcing lost the exact plan or its same-evaluation report.'
    Write-Host "Harness fixtures passed: $assertions assertions. No C++ or native benchmark build performed."
} finally {
    Remove-Item $scratch -Recurse -Force
}
