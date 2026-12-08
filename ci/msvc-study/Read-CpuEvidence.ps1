$ErrorActionPreference='Stop'
if($env:RUNNER_ENVIRONMENT -ne 'github-hosted'){throw 'Only isolated hosted metadata analysis is permitted'}
$headers=@{Authorization="Bearer $env:GH_TOKEN";Accept='application/vnd.github+json'}
$api='https://api.github.com/repos/yeelam-gordon/OpenCV-perf-tests'
$root=Join-Path $env:GITHUB_WORKSPACE 'cpu-evidence'
New-Item -ItemType Directory -Force $root | Out-Null
$vswhere=Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$vs=@(& $vswhere -products '*' -version '[18.0,19.0)' -format json | ConvertFrom-Json)[0]
$engine=Join-Path $vs.installationPath 'MSBuild\Current\Bin\arm64'
$engineRoot=Split-Path $engine
$resolver=[ResolveEventHandler]{
    param($sender,$eventArgs)
    $file=([Reflection.AssemblyName]::new($eventArgs.Name)).Name+'.dll'
    foreach($folder in @($engine,$engineRoot)){
        $candidate=Join-Path $folder $file
        if(Test-Path $candidate){
            Write-Host "REPLAY_RESOLVED $file FROM=$candidate"
            return [Reflection.Assembly]::LoadFrom($candidate)
        }
    }
    return $null
}
[AppDomain]::CurrentDomain.add_AssemblyResolve($resolver)
$buildAssembly=$null
foreach($dll in @('Microsoft.Build.Framework.dll','Microsoft.NET.StringTools.dll','Microsoft.Build.dll')){
    $path=Join-Path $engine $dll
    if(-not (Test-Path $path)){$path=Join-Path $engineRoot $dll}
    if(-not (Test-Path $path)){throw "Installed MSBuild dependency missing: $dll"}
    $assembly=[Reflection.Assembly]::LoadFrom($path)
    Write-Host "REPLAY_ASSEMBLY $($assembly.FullName) PATH=$path"
    if($dll -eq 'Microsoft.Build.dll'){$buildAssembly=$assembly}
}
$results=@()
$requests=@(
    @{run='48046388121';names=@('msvc-A-1','msvc-B-1')},
    @{run='48052233177';names=@('world-world-1')}
)
foreach($request in $requests){
    $run=Invoke-RestMethod "$api/actions/runs/$($request.run)" -Headers $headers
    if($run.status -ne 'completed'){throw 'CPU evidence replay is only permitted after target workload run completes'}
    $artifacts=(Invoke-RestMethod "$api/actions/runs/$($request.run)/artifacts?per_page=30" -Headers $headers).artifacts
    foreach($name in $request.names){
        $artifact=@($artifacts | Where-Object name -EQ $name)
        if($artifact.Count -ne 1){throw "Missing unique artifact $name"}
        $zip=Join-Path $root "$name.zip";$directory=Join-Path $root $name
        Invoke-WebRequest $artifact[0].archive_download_url -Headers $headers -OutFile $zip -UseBasicParsing
        Expand-Archive $zip -DestinationPath $directory -Force
        $observation=Get-Content (Join-Path $directory 'observation.json') -Raw | ConvertFrom-Json
        if(-not $observation.accepted){throw 'CPU calibration/analysis cannot use a rejected observation'}
        $cpu=[ordered]@{}
        $replay=[Activator]::CreateInstance($buildAssembly.GetType('Microsoft.Build.Logging.BinaryLogReplayEventSource',$true))
        $eventInfo=$replay.GetType().GetEvent('BuildStarted')
        $projectEvent=$replay.GetType().GetEvent('ProjectStarted')
        $statusEvent=$replay.GetType().GetEvent('StatusEventRaised')
        $callback={
            param($sender,$eventArgs)
            foreach($key in @('PROCESSOR_IDENTIFIER','PROCESSOR_ARCHITECTURE','PROCESSOR_LEVEL','PROCESSOR_REVISION','NUMBER_OF_PROCESSORS')){
                if($eventArgs.BuildEnvironment -and $eventArgs.BuildEnvironment[$key]){
                    $cpu[$key]=$eventArgs.BuildEnvironment[$key]
                }
            }
        }
        $handler=[System.Management.Automation.LanguagePrimitives]::ConvertTo($callback,$eventInfo.EventHandlerType)
        $propertyCallback={
            param($sender,$eventArgs)
            if($cpu['PROCESSOR_IDENTIFIER']){return}
            if($eventArgs.PSObject.Properties.Name -notcontains 'Properties'){return}
            foreach($property in $eventArgs.Properties){
                $key=$property.Key
                if(-not $key){$key=$property.Name}
                if($key -notin @('PROCESSOR_IDENTIFIER','PROCESSOR_ARCHITECTURE','PROCESSOR_LEVEL','PROCESSOR_REVISION','NUMBER_OF_PROCESSORS')){continue}
                $value=$property.Value
                if($null -eq $value){$value=$property.EvaluatedValue}
                if($null -ne $value){$cpu[$key]=[string]$value}
            }
        }
        $projectHandler=[System.Management.Automation.LanguagePrimitives]::ConvertTo($propertyCallback,$projectEvent.EventHandlerType)
        $statusHandler=[System.Management.Automation.LanguagePrimitives]::ConvertTo($propertyCallback,$statusEvent.EventHandlerType)
        try{
            $replay.add_BuildStarted($handler)
            $replay.add_ProjectStarted($projectHandler)
            $replay.add_StatusEventRaised($statusHandler)
            $replay.Replay((Join-Path $directory 'native.binlog'))
        }finally{
            $replay.remove_BuildStarted($handler)
            $replay.remove_ProjectStarted($projectHandler)
            $replay.remove_StatusEventRaised($statusHandler)
            if($replay -is [IDisposable]){$replay.Dispose()}
        }
        $knownName=if($observation.PSObject.Properties.Name -contains 'cpu'){@($observation.cpu.Name)}else{@()}
        $results += [ordered]@{artifact=$name;source_run=$request.run;accepted=$observation.accepted;known_cim_cpu=$knownName;cpu_environment=$cpu}
    }
}
$results | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $root 'cpu-environment.json')
$results | ConvertTo-Json -Depth 10 | Write-Host
