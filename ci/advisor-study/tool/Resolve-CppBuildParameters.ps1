#requires -Version 7.2
[CmdletBinding()]
param(
    [Parameter(Mandatory, Position = 0)][string] $Path,
    [string] $Configuration = 'Debug',
    [string] $Platform = 'x64',
    [string] $MSBuildPath,
    [ValidateRange(0, 2147483647)][int] $CompilerMemoryMiB = 0,
    [ValidateRange(0, 2147483647)][int] $CompilationMemoryBudgetMiB = 0
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'CppBuildAnalysis.psm1') -Force
$report = Get-CppBuildAnalysis @PSBoundParameters
[pscustomobject]@{
    InputPath = $report.InputPath
    Scope = $report.Scope
    Configuration = $report.Configuration
    Platform = $report.Platform
    MSBuildPath = $report.MSBuildPath
    CpuCapacity = $report.AvailableProcessorReference
    ProjectGraphWidth = $report.DeclaredProjectGraphWidth
    TranslationUnitOverlapUpperBound = $report.TranslationUnitOverlapUpperBound
    ProjectWorkers = $report.Recommendation.ProjectNodes
    CompilerBudget = $report.Recommendation.CompilerBudget
    CompilerWorkersPerProject = $report.Recommendation.CompilerWorkersPerProject
    Parameters = $report.Recommendation.Parameters
    RelativeParameters = $report.Recommendation.RelativeParameters
    RelativeRules = $report.Recommendation.RelativeRules
    ResolutionScope = $report.Recommendation.ResolutionScope
    Assessments = $report.Recommendation.Assessments
    Limitations = $report.Limitations
}
