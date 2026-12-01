#requires -Version 7.2
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not ('CppBuildAdvisor.ProjectGraphMetrics' -as [type])) {
    Add-Type -Path (Join-Path $PSScriptRoot 'ProjectGraphMetrics.cs')
}

function Find-CppMSBuild {
    param([string] $MSBuildPath)
    if ($MSBuildPath) {
        return (Get-Item -LiteralPath $MSBuildPath -ErrorAction Stop).FullName
    }
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (Test-Path -LiteralPath $vswhere) {
        $found = @(& $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 `
            -find 'MSBuild\Current\Bin\amd64\MSBuild.exe')
        if ($LASTEXITCODE -ne 0) { throw 'vswhere failed while locating C++ MSBuild.' }
        if ($found.Count -gt 0) { return $found[0] }
    }
    $command = Get-Command MSBuild.exe -ErrorAction SilentlyContinue
    if ($command) { return $command.Source }
    throw 'Visual Studio C++ MSBuild was not found. Install the C++ build tools or supply -MSBuildPath.'
}

function Get-CppBuildHardware {
    $cpus = @(Get-CimInstance Win32_Processor)
    $os = Get-CimInstance Win32_OperatingSystem
    [pscustomobject]@{
        ReportedCores = [int](($cpus | Measure-Object NumberOfCores -Sum).Sum)
        LogicalProcessors = [int](($cpus | Measure-Object NumberOfLogicalProcessors -Sum).Sum)
        ProcessProcessorCount = [Environment]::ProcessorCount
        ProcessorCountEnvironment = $env:NUMBER_OF_PROCESSORS
        InstalledMemoryMiB = [math]::Floor($os.TotalVisibleMemorySize / 1024)
        FreeMemorySnapshotMiB = [math]::Floor($os.FreePhysicalMemory / 1024)
    }
}

function Get-ProjectInstanceKey {
    param([string] $ProjectPath, [hashtable] $Properties)
    $pairs = @($Properties.Keys | Sort-Object | ForEach-Object { @($_, [string]$Properties[$_]) })
    return ([IO.Path]::GetFullPath($ProjectPath).ToLowerInvariant() + '|' +
        (ConvertTo-Json -InputObject $pairs -Compress -Depth 4))
}

function Invoke-CppProjectEvaluation {
    param([string] $MSBuildPath, [string] $ProjectPath, [hashtable] $Properties)
    $arguments = @($ProjectPath, '/nologo', '/noAutoResponse',
        '/getItem:ClCompile,ProjectReference,CustomBuild',
        '/getProperty:ConfigurationType,Configuration,Platform,WholeProgramOptimization,CLRSupport,UseMultiToolTask,MultiProcMaxCount,CL_MPCount,CL_MP,EnableClServerMode,UseMSBuildResourceManager,EnforceProcessCountAcrossBuilds,PreferredToolArchitecture,BuildPassReferences,BuildInParallel,OnlyReferenceAndBuildProjectsEnabledInSolutionConfiguration,BuildProjectReferences')
    foreach ($name in ($Properties.Keys | Sort-Object)) {
        $escaped = [Microsoft.Build.Evaluation.ProjectCollection]::Escape([string]$Properties[$name])
        $arguments += "/p:$name=$escaped"
    }
    $output = @(& $MSBuildPath @arguments 2>&1)
    if ($LASTEXITCODE -ne 0) {
        throw "Evaluation failed for '$ProjectPath'. No targets were requested.`n$($output -join "`n")"
    }
    try { return ($output -join "`n") | ConvertFrom-Json -AsHashtable }
    catch { throw "MSBuild did not return valid evaluation JSON for '$ProjectPath': $($_.Exception.Message)`n$($output -join "`n")" }
}

function Get-ReferenceProperties {
    param([hashtable] $ParentProperties, [hashtable] $Reference, [Collections.Generic.List[string]] $Limitations)
    $properties = $ParentProperties.Clone()
    if ($Reference.ContainsKey('GlobalPropertiesToRemove')) {
        foreach ($name in $Reference.GlobalPropertiesToRemove.Split(';', [StringSplitOptions]::RemoveEmptyEntries)) {
            $properties.Remove($name.Trim())
        }
    }
    foreach ($metadata in @('SetConfiguration', 'SetPlatform', 'AdditionalProperties')) {
        if (-not $Reference.ContainsKey($metadata) -or -not $Reference[$metadata]) { continue }
        foreach ($assignment in $Reference[$metadata].Split(';', [StringSplitOptions]::RemoveEmptyEntries)) {
            $parts = $assignment.Split('=', 2)
            if ($parts.Length -ne 2) { throw "Unsupported $metadata on reference '$($Reference.Identity)': $assignment" }
            $properties[$parts[0].Trim()] = [Microsoft.Build.Evaluation.ProjectCollection]::Unescape($parts[1])
        }
    }
    foreach ($metadata in @('UndefineProperties', 'Properties', 'Targets')) {
        if ($Reference.ContainsKey($metadata) -and $Reference[$metadata]) {
            $Limitations.Add("Reference '$($Reference.Identity)' has $metadata metadata; target-specific dependency semantics require review.")
        }
    }
    return $properties
}

function New-CppParameterRecommendation {
    param($Metrics, [int] $AvailableProcessors, [int] $CompilerMemoryMiB, [int] $CompilationMemoryBudgetMiB)
    if (($CompilerMemoryMiB -gt 0) -ne ($CompilationMemoryBudgetMiB -gt 0)) {
        throw 'Supply both -CompilerMemoryMiB and -CompilationMemoryBudgetMiB, or neither.'
    }
    $budget = [int][math]::Min($AvailableProcessors, $Metrics.TranslationUnitOverlapUpperBound)
    $memoryCap = $null
    if ($CompilerMemoryMiB -gt 0) {
        $memoryCap = [int][math]::Floor($CompilationMemoryBudgetMiB / $CompilerMemoryMiB)
        if ($budget -gt 0 -and $memoryCap -lt 1) { throw 'The supplied compilation memory budget cannot accommodate one compiler.' }
        $budget = [math]::Min($budget, $memoryCap)
    }
    $projectNodes = [int][math]::Min($AvailableProcessors, $Metrics.ProjectWidth)
    if ($budget -gt 0) { $projectNodes = [math]::Min($projectNodes, $budget) }
    $relativeParameters = [Collections.Generic.List[string]]::new()
    $relativeParameters.Add('/m:$ProjectWorkers')
    $relativeRules = [ordered]@{
        CpuCapacity = 'min(OS logical processors, process-visible processor count), detected at invocation time'
        CompilerBudget = "min(CpuCapacity, $($Metrics.TranslationUnitOverlapUpperBound))"
        ProjectWorkers = $(if ($budget -gt 0) { "min(CpuCapacity, $($Metrics.ProjectWidth), CompilerBudget)" } else { "min(CpuCapacity, $($Metrics.ProjectWidth))" })
    }
    $compilerWorkersPerProject = 0
    if ($budget -gt 0) {
        $compilerWorkersPerProject = [int][math]::Max(1, [math]::Floor($budget / $projectNodes))
        $relativeRules.CompilerWorkersPerProject = 'max(1, floor(CompilerBudget / ProjectWorkers)), conventional /MP alternative only'
    }
    $reasons = [Collections.Generic.List[string]]::new()
    $reasons.Add("Project nodes are capped by declared graph width ($($Metrics.ProjectWidth)) and process-visible CPU count ($AvailableProcessors).")
    if ($budget -gt 0) {
        foreach ($parameter in @('/p:CL_MP=true', '/p:UseMultiToolTask=true',
            '/p:EnforceProcessCountAcrossBuilds=true', '/p:MultiProcMaxCount=$CompilerBudget')) {
            $relativeParameters.Add($parameter)
        }
        $reasons.Add("The MTT candidate shares $budget compiler slots instead of multiplying a per-project /MP allowance.")
    }
    else { $reasons.Add('No active translation units were found; no compiler-parallelism settings are proposed.') }
    $reasons.Add("The declared graph permits at most $($Metrics.TranslationUnitOverlapUpperBound) overlapping translation units before intra-project prerequisites.")
    if ($null -ne $memoryCap) {
        $relativeRules.MemoryJobCap = 'floor(CompilationMemoryBudgetMiB / CompilerMemoryMiB), supplied for the invocation machine'
        $relativeRules.CompilerBudget = "min(CpuCapacity, $($Metrics.TranslationUnitOverlapUpperBound), MemoryJobCap)"
        $reasons.Add("Caller-supplied memory estimates cap compilation at $memoryCap jobs; this was not measured by the tool.")
    }
    $parameters = @($relativeParameters | ForEach-Object {
        $_.Replace('$ProjectWorkers', [string]$projectNodes).Replace('$CompilerBudget', [string]$budget)
    })
    [pscustomobject]@{
        Status = 'Static starting candidate, not a measured optimum'
        RelativeParameters = $relativeParameters.ToArray()
        RelativeRules = [pscustomobject]$relativeRules
        ResolutionScope = 'Numbers below apply only to this analysis invocation; rerun the resolver on the build machine'
        ProjectNodes = $projectNodes
        CompilerBudget = $budget
        CompilerWorkersPerProject = $compilerWorkersPerProject
        MemoryJobCap = $memoryCap
        Evidence = [pscustomobject]@{
            Graph = 'Computed for the declared evaluated native project DAG'
            CPU = 'Reported by the OS/runtime, not measured throughput'
            Scheduling = 'Heuristic starting candidate; compatibility and speed need validation'
            Memory = $(if ($null -eq $memoryCap) { 'Unknown: no compiler memory estimate supplied' } else { 'Bounded using caller-supplied estimates, not measured here' })
        }
        Parameters = $parameters
        Reasons = $reasons.ToArray()
    }
}

function Get-CppParameterAssessments {
    param([object[]] $Projects, $Recommendation, [bool] $SupportsMultithreadedMode)
    $definitions = @(
        @('/m', '', '$ProjectWorkers', 'SelectedCandidate', 'Project concurrency is machine-relative, capped by the absolute declared project width.', $true),
        @('CL_MP', 'CL_MP', 'true', 'SelectedCandidate', 'VC target input for parallel compilation. MSVC /MP is not a direct MSBuild command-line switch.', $true),
        @('CL_MPCount (MSVC /MPN)', 'CL_MPCount', '$CompilerWorkersPerProject', 'Alternative', 'Conventional per-project /MP allowance: floor the total compiler budget across project workers. Not an additional independent MTT budget; dependencies can leave this allocation underused.', $true),
        @('UseMultiToolTask', 'UseMultiToolTask', 'true', 'SelectedCandidate', 'Candidate finer-grained scheduler; process overhead can hurt small translation units.', $true),
        @('EnforceProcessCountAcrossBuilds', 'EnforceProcessCountAcrossBuilds', 'true', 'SelectedCandidate', 'Shares the MTT process budget across participating builds, not all tool threads or unrelated processes.', $true),
        @('MultiProcMaxCount', 'MultiProcMaxCount', '$CompilerBudget', 'SelectedCandidate', 'Total participating compiler budget is relative to invocation-machine CPU capacity and capped by static file overlap and optional supplied memory limits.', $true),
        @('UseMSBuildResourceManager', 'UseMSBuildResourceManager', 'A/B test true versus current', 'Experiment', 'Coordinates participating resource requests, including tools outside the compiler-only budget. Performance is workload-dependent.', $true),
        @('EnableClServerMode', 'EnableClServerMode', 'A/B test true versus current', 'Experiment', 'May reduce compiler-process startup overhead. Confirm installed toolset behavior and incremental correctness.', $true),
        @('PreferredToolArchitecture', 'PreferredToolArchitecture', 'Consider x64 if supported and not already selected', 'Review', 'Inspect the evaluated host preference. x64 compiler availability and actual tool selection are not certified by this evaluation.', $true),
        @('/nr', '', 'Keep default true unless lifecycle isolation requires false', 'KeepDefault', 'MSBuild defaults to worker-node reuse. Benefit depends on repeated invocations; CI cleanup may favor false.', $true),
        @('/v', '', 'minimal', 'Optional', 'Reduce console logging overhead. Diagnostic verbosity is for investigation, not the throughput baseline.', $true),
        @('/mt', '', 'Do not enable automatically', 'Experiment', 'Boolean experimental mode, not a thread count. CLI help support does not establish C++ task compatibility or speed.', $true),
        @('BuildPassReferences', 'BuildPassReferences', 'Review phased-build compatibility before trying true', 'Review', 'Requires the documented BuildGenerateSources;BuildCompile;BuildLink target sequence and dependency/custom-target validation; not a standalone flag change.', $true),
        @('BuildInParallel', 'BuildInParallel', 'Inspect task/target consumption', 'Review', 'The evaluated property is not proof every MSBuild/custom-build task consumes it. A blanket /p override is not a universal parallelism switch.', $false)
    )
    foreach ($definition in $definitions) {
        $name, $property, $suggested, $disposition, $reason, $requiresMeasurement = $definition
        $current = 'Not recorded: build invocation switch'
        if ($property) {
            $values = @($Projects | ForEach-Object {
                $value = $_.CurrentSettings[$property]
                if ([string]::IsNullOrWhiteSpace($value)) { '(unset at evaluation)' } else { [string]$value }
            } | Sort-Object -Unique)
            $current = $values -join '; '
        }
        if ($name -eq '/mt' -and -not $SupportsMultithreadedMode) {
            $disposition = 'Unsupported'
            $suggested = 'Omit'
            $reason = 'The selected MSBuild executable does not advertise multithreaded mode in its CLI help.'
            $requiresMeasurement = $false
        }
        if ($Recommendation.CompilerBudget -eq 0 -and $name -in @('CL_MP', 'CL_MPCount (MSVC /MPN)',
            'UseMultiToolTask', 'EnforceProcessCountAcrossBuilds', 'MultiProcMaxCount', 'EnableClServerMode')) {
            $disposition = 'NotApplicable'
            $suggested = 'Omit: no standard compiler work'
            $requiresMeasurement = $false
        }
        [pscustomobject]@{
            Setting = $name; Current = $current; Suggested = $suggested
            Disposition = $disposition; Reason = $reason
            RequiresMeasurement = $requiresMeasurement
        }
    }
}

function Get-CppBuildAnalysis {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string] $Path,
        [string] $Configuration = 'Debug',
        [string] $Platform = 'x64',
        [string] $MSBuildPath,
        [ValidateRange(0, 2147483647)][int] $CompilerMemoryMiB = 0,
        [ValidateRange(0, 2147483647)][int] $CompilationMemoryBudgetMiB = 0
    )
    $inputItem = Get-Item -LiteralPath $Path
    $msbuild = Find-CppMSBuild $MSBuildPath
    $versionOutput = @(& $msbuild /nologo /noAutoResponse /version 2>&1)
    if ($LASTEXITCODE -ne 0) { throw "Cannot query MSBuild version: $($versionOutput -join "`n")" }
    $version = [version]($versionOutput[-1].ToString().Trim())
    if ($version -lt [version]'17.8') { throw "MSBuild 17.8+ is required for evaluation-only JSON; found $version." }
    $helpOutput = @(& $msbuild /nologo /noAutoResponse '/?' 2>&1)
    if ($LASTEXITCODE -ne 0) { throw "Cannot query MSBuild CLI capabilities: $($helpOutput -join "`n")" }
    $capabilities = [pscustomobject]@{
        SupportsMultithreadedMode = ($helpOutput -join "`n") -match '(?i)\bmultiThreaded\b'
    }
    if (-not ('Microsoft.Build.Construction.SolutionFile' -as [type])) {
        $assemblyDirectory = Split-Path $msbuild
        $frameworkPath = Join-Path $assemblyDirectory 'Microsoft.Build.Framework.dll'
        if (-not (Test-Path -LiteralPath $frameworkPath)) {
            $frameworkPath = Join-Path (Split-Path $assemblyDirectory) 'Microsoft.Build.Framework.dll'
        }
        Add-Type -Path $frameworkPath
        Add-Type -Path (Join-Path $assemblyDirectory 'Microsoft.Build.dll')
    }
    $hardware = Get-CppBuildHardware
    $cpuCount = [math]::Min($hardware.LogicalProcessors, $hardware.ProcessProcessorCount)
    if ($cpuCount -lt 1) { throw 'The OS/runtime did not report a positive available processor count.' }
    $limitations = [Collections.Generic.List[string]]::new()
    $limitations.Add('Evaluation is not a sandbox: analyze only trusted projects. Imports and property functions are evaluated, but no build targets are requested.')
    $limitations.Add('Graph widths are exact for the evaluated declared project DAG, not for unobserved target-time dependencies or phased builds.')
    $limitations.Add('Source sizes do not predict compile time. PCH, modules, generated inputs, custom targets, linking, storage and memory contention can reduce usable parallelism.')
    $limitations.Add('Free RAM is a snapshot, not a compiler memory budget. Peak compiler/linker memory and build timings are not measured.')
    $limitations.Add('MTT is a scheduling candidate, not a proven acceleration. /mt, compiler-server mode and Resource Manager are not enabled automatically.')
    $limitations.Add('Project configuration/toolset validation targets are not executed. Solution mappings are checked, but standalone/folder configuration validity is not certified by evaluation.')

    $baseProperties = @{ Configuration = $Configuration; Platform = $Platform }
    $queue = [Collections.Generic.Queue[object]]::new()
    $solutionEntries = @{}
    $solution = $null
    $unsupported = [Collections.Generic.List[string]]::new()
    $skippedReferences = [Collections.Generic.List[object]]::new()
    $scope = 'Project'
    if ($inputItem.PSIsContainer) {
        $scope = 'Folder'
        foreach ($project in (Get-ChildItem -LiteralPath $inputItem.FullName -Filter '*.vcxproj' -File -Recurse | Sort-Object FullName)) {
            $queue.Enqueue(@{ Path = $project.FullName; Properties = $baseProperties.Clone() })
        }
        $limitations.Add('Folder mode includes all discovered .vcxproj files and their references, but not solution-only dependencies or build-selection mappings. /m assumes a common solution/traversal invocation.')
    }
    elseif ($inputItem.Extension -eq '.sln') {
        $scope = 'Solution'
        $solution = [Microsoft.Build.Construction.SolutionFile]::Parse($inputItem.FullName)
        $solutionConfiguration = "$Configuration|$Platform"
        if ($solutionConfiguration -notin @($solution.SolutionConfigurations | ForEach-Object FullName)) {
            throw "Solution configuration '$solutionConfiguration' does not exist. Available: $($solution.SolutionConfigurations.FullName -join ', ')."
        }
        $baseProperties.SolutionDir = $inputItem.DirectoryName + [IO.Path]::DirectorySeparatorChar
        $baseProperties.SolutionPath = $inputItem.FullName
        $baseProperties.SolutionName = $inputItem.BaseName
        $baseProperties.SolutionFileName = $inputItem.Name
        $baseProperties.SolutionExt = '.sln'
        $baseProperties.BuildingSolutionFile = 'true'
        foreach ($project in $solution.ProjectsInOrder) {
            if (-not $project.ProjectConfigurations.ContainsKey($solutionConfiguration)) { continue }
            $mapping = $project.ProjectConfigurations[$solutionConfiguration]
            $properties = $baseProperties.Clone()
            $properties.Configuration = $mapping.ConfigurationName
            $properties.Platform = $mapping.PlatformName
            $entry = @{ Path = $project.AbsolutePath; Properties = $properties; SolutionProject = $project; IncludeInBuild = $mapping.IncludeInBuild }
            $solutionEntries[$project.AbsolutePath] = $entry
            if ($mapping.IncludeInBuild) {
                if ([IO.Path]::GetExtension($project.AbsolutePath) -eq '.vcxproj') { $queue.Enqueue($entry) }
                else { $unsupported.Add($project.AbsolutePath) }
            }
        }
    }
    elseif ($inputItem.Extension -eq '.vcxproj') { $queue.Enqueue(@{ Path = $inputItem.FullName; Properties = $baseProperties.Clone() }) }
    else { throw 'Input must be a .sln, a .vcxproj, or a folder of C++ projects. .slnx is not supported.' }
    if ($queue.Count -eq 0) { throw 'No selected C++ projects were found for this scope/configuration.' }

    $nodes = [Collections.Generic.List[object]]::new()
    $byKey = @{}
    while ($queue.Count -gt 0) {
        $entry = $queue.Dequeue()
        $projectPath = [IO.Path]::GetFullPath($entry.Path)
        $key = Get-ProjectInstanceKey $projectPath $entry.Properties
        if ($byKey.ContainsKey($key)) { continue }
        if (-not (Test-Path -LiteralPath $projectPath -PathType Leaf)) { throw "Referenced project does not exist: $projectPath" }
        $evaluated = Invoke-CppProjectEvaluation $msbuild $projectPath $entry.Properties
        if ($evaluated.Properties.ConfigurationType -notin 'Application', 'DynamicLibrary', 'StaticLibrary', 'Utility') {
            $limitations.Add("Project '$projectPath' has configuration type '$($evaluated.Properties.ConfigurationType)'; external/custom build scheduling is not modeled by the MTT candidate.")
        }
        $compileItems = @($evaluated.Items.ClCompile | Where-Object { $_['ExcludedFromBuild'] -ne 'true' })
        $customItems = @($evaluated.Items.CustomBuild | Where-Object { $_['ExcludedFromBuild'] -ne 'true' })
        $standardCompilation = $evaluated.Properties.ConfigurationType -in 'Application', 'DynamicLibrary', 'StaticLibrary'
        if (-not $standardCompilation -and $compileItems.Count -gt 0) {
            $limitations.Add("Project '$projectPath' declares ClCompile items but is not a standard compiling configuration; those items are not counted as standard compiler work.")
        }
        $sourceBytes = 0L
        $missingSources = [Collections.Generic.List[string]]::new()
        foreach ($item in $compileItems) {
            if (Test-Path -LiteralPath $item.FullPath -PathType Leaf) { $sourceBytes += (Get-Item -LiteralPath $item.FullPath).Length }
            else { $missingSources.Add($item.FullPath) }
        }
        $node = [pscustomobject]@{
            Index = $nodes.Count; Key = $key; Path = $projectPath
            Configuration = $evaluated.Properties.Configuration; Platform = $evaluated.Properties.Platform
            ConfigurationType = $evaluated.Properties.ConfigurationType
            DeclaredCompileItems = $compileItems.Count
            ActiveTranslationUnits = $(if ($standardCompilation) { $compileItems.Count } else { 0 })
            ExistingSourceBytes = $sourceBytes
            MissingOrGeneratedSources = $missingSources.ToArray()
            PchCreators = @($compileItems | Where-Object { $_['PrecompiledHeader'] -eq 'Create' }).Count
            ModuleLikeSources = @($compileItems | Where-Object { [IO.Path]::GetExtension($_.Identity) -in '.ixx', '.cppm' }).Count
            CustomBuildItems = $customItems.Count; CurrentSettings = $evaluated.Properties
            DependencyKeys = [Collections.Generic.List[string]]::new()
        }
        $byKey[$key] = $node
        $nodes.Add($node)
        $references = [Collections.Generic.List[object]]::new()
        $onlyEnabled = $evaluated.Properties.OnlyReferenceAndBuildProjectsEnabledInSolutionConfiguration -ne 'false'
        foreach ($reference in $evaluated.Items.ProjectReference) {
            $referencePath = [IO.Path]::GetFullPath($reference.FullPath)
            if ($reference['BuildReference'] -eq 'false' -or $evaluated.Properties.BuildProjectReferences -eq 'false') {
                $skippedReferences.Add([pscustomobject]@{ Parent = $projectPath; Path = $referencePath; Reason = 'BuildReference or BuildProjectReferences is false' })
                continue
            }
            if ($solutionEntries.ContainsKey($referencePath) -and -not $solutionEntries[$referencePath].IncludeInBuild -and
                $onlyEnabled -and $reference['BuildReference'] -ne 'true') {
                $skippedReferences.Add([pscustomobject]@{ Parent = $projectPath; Path = $referencePath; Reason = 'Reference is disabled in this solution configuration' })
                continue
            }
            if ([IO.Path]::GetExtension($referencePath) -ne '.vcxproj') {
                $unsupported.Add($referencePath)
                continue
            }
            $properties = $entry.Properties
            $effectiveReference = $reference
            if ($solutionEntries.ContainsKey($referencePath)) {
                $properties = $solutionEntries[$referencePath].Properties
                $effectiveReference = $reference.Clone()
                $effectiveReference.SetConfiguration = "Configuration=$($properties.Configuration)"
                $effectiveReference.SetPlatform = "Platform=$($properties.Platform)"
            }
            elseif ($null -ne $solution) {
                $properties = $properties.Clone()
                $properties.Remove('Configuration')
                $properties.Remove('Platform')
                $limitations.Add("Reference '$referencePath' is outside the solution configuration map; parent Configuration/Platform are unset before applying explicit reference metadata.")
            }
            $properties = Get-ReferenceProperties $properties $effectiveReference $limitations
            $references.Add(@{ Path = $referencePath; Properties = $properties })
        }
        if ($null -ne $solution -and $solutionEntries.ContainsKey($projectPath)) {
            foreach ($guid in $solutionEntries[$projectPath].SolutionProject.Dependencies) {
                $dependency = $solution.ProjectsByGuid[$guid]
                if (-not $solutionEntries.ContainsKey($dependency.AbsolutePath)) {
                    $limitations.Add("No configuration mapping for solution dependency '$($dependency.AbsolutePath)'.")
                    continue
                }
                if ([IO.Path]::GetExtension($dependency.AbsolutePath) -ne '.vcxproj') {
                    $unsupported.Add($dependency.AbsolutePath)
                    continue
                }
                if (-not $solutionEntries[$dependency.AbsolutePath].IncludeInBuild -and $onlyEnabled) {
                    $skippedReferences.Add([pscustomobject]@{ Parent = $projectPath; Path = $dependency.AbsolutePath; Reason = 'Solution dependency is disabled in this configuration' })
                    continue
                }
                $references.Add($solutionEntries[$dependency.AbsolutePath])
            }
        }
        foreach ($reference in $references) {
            $dependencyKey = Get-ProjectInstanceKey $reference.Path $reference.Properties
            if (-not $node.DependencyKeys.Contains($dependencyKey)) { $node.DependencyKeys.Add($dependencyKey) }
            $queue.Enqueue($reference)
        }
    }
    if ($unsupported.Count -gt 0) {
        $limitations.Add('Selected or referenced non-C++ projects are not evaluated. Their dependency and resource effects are omitted; the candidate applies only to the native subgraph.')
    }
    $dependencies = [int[][]]::new($nodes.Count)
    foreach ($node in $nodes) {
        $dependencies[$node.Index] = [int[]]@($node.DependencyKeys | ForEach-Object { $byKey[$_].Index })
    }
    $metrics = [CppBuildAdvisor.ProjectGraphMetrics]::Calculate($dependencies, [int[]]@($nodes | ForEach-Object ActiveTranslationUnits))
    $recommendation = New-CppParameterRecommendation $metrics $cpuCount $CompilerMemoryMiB $CompilationMemoryBudgetMiB
    $assessments = @(Get-CppParameterAssessments $nodes.ToArray() $recommendation $capabilities.SupportsMultithreadedMode)
    $recommendation | Add-Member -NotePropertyName Assessments -NotePropertyValue $assessments
    $recommendation | Add-Member -NotePropertyName DiagnosticSuggestions -NotePropertyValue @(
        [pscustomobject]@{ Setting = '/bl:<file>'; Reason = 'Binary build log for scheduling, task costs and unexpected rebuilds; diagnostic, not a speed switch.' },
        [pscustomobject]@{ Setting = '/detailedSummary'; Reason = 'Worker scheduling/utilization summary; diagnostic, not a speed switch.' }
    )
    [pscustomobject]@{
        InputPath = $inputItem.FullName; Scope = $scope
        Configuration = $Configuration; Platform = $Platform
        MSBuildPath = $msbuild; MSBuildVersion = $version.ToString(); Hardware = $hardware
        MSBuildCapabilities = $capabilities
        AvailableProcessorReference = $cpuCount
        ProjectInstances = $nodes.Count; DeclaredProjectGraphWidth = $metrics.ProjectWidth
        DependencyDepthInProjects = $metrics.DependencyDepth
        TranslationUnitOverlapUpperBound = $metrics.TranslationUnitOverlapUpperBound
        ActiveTranslationUnits = [long](($nodes | Measure-Object ActiveTranslationUnits -Sum).Sum)
        ExistingSourceBytes = [long](($nodes | Measure-Object ExistingSourceBytes -Sum).Sum)
        Projects = $nodes.ToArray(); OmittedNonCppProjects = @($unsupported | Sort-Object -Unique)
        SkippedProjectReferences = $skippedReferences.ToArray()
        Recommendation = $recommendation
        Limitations = @($limitations | Select-Object -Unique)
    }
}

Export-ModuleMember -Function Get-CppBuildAnalysis
