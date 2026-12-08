function Export-CompileProof($Build,$Destination,[string]$ExpectedFlag='') {
    New-Item -ItemType Directory -Force $Destination | Out-Null
    $scratch='(?i)\\(?:CompilerId[^\\]*|CMakeScratch|TryCompile[^\\]*)\\'
    $files=@(Get-ChildItem $Build -Recurse -Filter 'CL.command*.tlog' -File | Where-Object {
        $_.FullName -notmatch $scratch -and
        $_.FullName.Substring($Build.Length+1) -match '(?i)(?:^|\\)Release\\'
    })
    $records=@(); $c=0; $cpp=0
    foreach($f in $files){
        $relative=$f.FullName.Substring($Build.Length+1)
        $target=Join-Path $Destination $relative
        New-Item -ItemType Directory -Force (Split-Path $target) | Out-Null
        Copy-Item $f.FullName $target
        $lines=@(Get-Content $f.FullName)
        for($i=0;$i -lt $lines.Count-1;$i++){
            if($lines[$i] -notmatch '^\^'){continue}
            $cmd=$lines[$i+1]
            foreach($src in ($lines[$i].Substring(1) -split '\|')){
                if($src -match $scratch -or $src -notmatch '(?i)\.(c|cpp|cxx|cc)$'){continue}
                if($ExpectedFlag -and $cmd -notmatch "(?i)(?:^|\s)$([regex]::Escape($ExpectedFlag))(?=\s|$)"){
                    throw "Missing $ExpectedFlag in evaluated Release workload command for $src"
                }
                if($src -match '(?i)\.c$'){$c++}else{$cpp++}
                $records += [pscustomobject]@{source=$src;command=$cmd;tlog=$relative}
            }
        }
    }
    $records | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $Destination 'commands.json')
    if($c -lt 1 -or $cpp -lt 1){throw "Missing actual non-scratch Release C or C++ command evidence: C=$c CXX=$cpp"}
    return @{c=$c;cxx=$cpp;tlogs=$files.Count;scope='Non-scratch Release compilation only; compiler-ID, CMakeScratch, TryCompile and other configurations excluded'}
}

function Test-CompileProofScope($Root,$Evidence) {
    # Regression: scratch commands omit workload flags, but real C/C++ must carry them.
    $cases=@{
        'CMakeFiles\4.5.1\CompilerIdC\Release\id.tlog\CL.command.1.tlog'=@('^C:\fixture\CMakeFiles\4.5.1\CompilerIdC\CMakeCCompilerId.c','/c /nologo')
        'CMakeFiles\CMakeScratch\TryCompile-123\Release\try.tlog\CL.command.1.tlog'=@('^C:\fixture\CMakeFiles\CMakeScratch\TryCompile-123\test.c','/c /nologo')
        'fixture.dir\Debug\fixture.tlog\CL.command.1.tlog'=@('^C:\fixture\one.c','/c /nologo')
        'fixture.dir\Release\fixture.tlog\CL.command.1.tlog'=@('^C:\fixture\one.c','/c /cgthreads1','^C:\fixture\two.cpp','/c /cgthreads1')
    }
    foreach($relative in $cases.Keys){
        $p=Join-Path $Root $relative
        New-Item -ItemType Directory -Force (Split-Path $p) | Out-Null
        $cases[$relative] | Set-Content $p
    }
    $known=Join-Path $Root 'CMakeFiles\4.5.1\CompilerIdC\Debug\known.tlog\CL.command.1.tlog'
    New-Item -ItemType Directory -Force (Split-Path $known) | Out-Null
    Copy-Item (Join-Path $PSScriptRoot 'fixtures\known-compiler-id.tlog') $known
    $positive=Export-CompileProof $Root (Join-Path $Evidence 'collector-positive') '/cgthreads1'
    if($positive.c -ne 1 -or $positive.cxx -ne 1 -or $positive.tlogs -ne 1){throw 'Collector accepted non-workload records'}
    $real=Join-Path $Root 'fixture.dir\Release\fixture.tlog\CL.command.1.tlog'
    @('^C:\fixture\one.c','/c /cgthreads1','^C:\fixture\two.cpp','/c /nologo') | Set-Content $real
    $rejected=$false
    try { $null=Export-CompileProof $Root (Join-Path $Evidence 'collector-negative') '/cgthreads1' }
    catch {
        if($_.ToString() -notmatch 'Missing /cgthreads1.*two.cpp'){throw}
        $rejected=$true
    }
    if(-not $rejected){throw 'Collector failed to reject a real workload C++ command missing its option'}
    @{scratch_excluded=$true;debug_excluded=$true;real_c_and_cxx_required=$true;missing_real_option_rejected=$true} |
        ConvertTo-Json | Set-Content (Join-Path $Evidence 'collector-regression.json')
}
