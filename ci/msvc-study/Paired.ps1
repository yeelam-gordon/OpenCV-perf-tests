param([Parameter(Mandatory)][ValidateSet('modular','world')][string]$Workload)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if($env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:RUNNER_ARCH -ne 'ARM64'){throw 'Genuine hosted ARM64 required'}
$repo=Split-Path (Split-Path $PSScriptRoot)
$evidence=Join-Path $repo "paired-evidence\$Workload"
if(Test-Path $evidence){throw 'Paired evidence must not already exist'}
New-Item -ItemType Directory -Force $evidence | Out-Null
$shared=Join-Path $env:GITHUB_WORKSPACE "paired-shared-$Workload"
New-Item -ItemType Directory $shared | Out-Null
$source=Join-Path $shared 'opencv';$downloads=Join-Path $shared 'downloads'
New-Item -ItemType Directory $downloads | Out-Null
$env:MSVC_STUDY_VERIFY_CLEANUP='1'
$cases=if($Workload -eq 'modular'){@('A','B','B','A')}else{@('world','pch','pch','world')}
$state=[ordered]@{
    status='running';accepted=$false;workload=$Workload;sequence=$cases
    run_id=$env:GITHUB_RUN_ID;workflow_commit=$env:GITHUB_SHA;runner_name=$env:RUNNER_NAME
    runner_environment=$env:RUNNER_ENVIRONMENT;image=$env:ImageVersion
    cpu=@(Get-CimInstance Win32_Processor | Select-Object Name,NumberOfLogicalProcessors)
    process_cpu_count=[Environment]::ProcessorCount
    cache_policy='Only pinned source, download cache and OS/file caches may persist. Distinct initially absent output/temp/install roots; no object/PCH/compiler cache restored or reused. Separate PowerShell process per observation. All build outputs retained, never copied into another build.'
    observations=@();process_checks=@()
}
function Save {$state | ConvertTo-Json -Depth 40 | Set-Content (Join-Path $evidence 'paired.json')}
function Assert-NoBuildServers([string]$Phase){
    $tools=@(Get-CimInstance Win32_Process | Where-Object Name -Match '^(?:MSBuild|MSBuildTaskHost|ClServer|cl|link|mspdbsrv|Tracker|VCTIP)\.exe$' |
        Select-Object ProcessId,ParentProcessId,Name,ExecutablePath,CommandLine)
    $state.process_checks+=@{phase=$Phase;utc=[DateTime]::UtcNow.ToString('o');remaining=$tools}
    Save
    if($tools.Count){throw "Compiler/build-server process exists between observations at $Phase; refusing reuse"}
}
try{
    Assert-NoBuildServers 'before-first-control'
    $counts=@{}
    for($i=0;$i -lt 4;$i++){
        $case=$cases[$i]
        if(-not $counts.ContainsKey($case)){$counts[$case]=0}
        $counts[$case]++
        $slot='{0:D2}-{1}' -f ($i+1),$case
        $script=if($Workload -eq 'modular'){'Run.ps1'}else{'World.ps1'}
        $arguments=@('-NoLogo','-NoProfile','-NonInteractive','-File',(Join-Path $PSScriptRoot $script),
            '-Case',$case,'-Observation',"$($counts[$case])",'-StudySlot',$slot,
            '-SharedSource',$source,'-SharedDownloads',$downloads)
        if($Workload -eq 'modular'){$arguments+='-SkipFixtures'}
        & (Get-Command pwsh.exe -CommandType Application | Select-Object -First 1).Source @arguments
        if($LASTEXITCODE -ne 0){throw "Slot $slot failed; no remaining builds permitted"}
        $observation=Get-Content (Join-Path $evidence "$slot\observation.json") -Raw | ConvertFrom-Json
        if(-not $observation.accepted -or $observation.runner_name -ne $state.runner_name -or $observation.process_cpu_count -ne $state.process_cpu_count -or ($observation.cpu.Name -join ';') -ne ($state.cpu.Name -join ';')){throw 'Accepted same-VM/N/CPU observation guard failed'}
        $state.observations+=@{slot=$slot;record=$observation}
        Assert-NoBuildServers "after-$slot"
        $results=@(Get-ChildItem (Join-Path $evidence $slot) -Filter '*.result.json')
        foreach($file in $results){
            $r=Get-Content $file.FullName -Raw | ConvertFrom-Json
            if(-not $r.owned_descendants_verified_exited){throw "Missing per-command owned cleanup proof: $($file.Name)"}
        }
        Save
    }
    $state.accepted=$true;$state.status='completed'
}catch{
    $state.status='failed';$state.error=$_.ToString();throw
}finally{
    Save
}
