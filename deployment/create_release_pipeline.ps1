<#
.SYNOPSIS
Connects the three project workspaces to native Fabric release stages.
#>
param(
    [Parameter(Mandatory)][string]$SubscriptionId,
    [Parameter(Mandatory)][string]$StatePath
)

. "$PSScriptRoot\fabric_api.ps1"
$state = Get-Content -LiteralPath $StatePath -Raw | ConvertFrom-Json
$name = 'deployment_housing_release'
$matches = @(Get-FabricCollection -Path 'deploymentPipelines' -SubscriptionId $SubscriptionId |
    Where-Object displayName -eq $name)
if ($matches.Count -gt 1) { throw 'The housing deployment pipeline name is ambiguous.' }
if ($matches.Count -eq 0) {
    $pipeline = Invoke-FabricRequest -Method POST -Path 'deploymentPipelines' -SubscriptionId $SubscriptionId -Body @{
        displayName = $name
        description = 'Promotes checked housing analytics definitions from development to testing and production.'
        stages = @(
            @{ displayName='stage_dev'; description='Builds and checks housing project changes.'; isPublic=$false },
            @{ displayName='stage_test'; description='Verifies releases and recovery before production approval.'; isPublic=$false },
            @{ displayName='stage_prod'; description='Holds the approved housing project release.'; isPublic=$false }
        )
    }
} else { $pipeline = $matches[0] }
$stages = @(Get-FabricCollection -Path "deploymentPipelines/$($pipeline.id)/stages" -SubscriptionId $SubscriptionId)
foreach ($environment in @('dev','test','prod')) {
    $stage = @($stages | Where-Object displayName -eq ('stage_' + $environment))
    if ($stage.Count -ne 1) { throw ('The expected release stage is missing or ambiguous: ' + $environment) }
    $workspaceId = $state.environments.$environment.workspace_id
    if ($stage[0].workspaceId -and $stage[0].workspaceId -ne $workspaceId) {
        throw 'A release stage belongs to another workspace. No reassignment is attempted.'
    }
    if (-not $stage[0].workspaceId) {
        Invoke-FabricRequest -Method POST -Path "deploymentPipelines/$($pipeline.id)/stages/$($stage[0].id)/assignWorkspace" -SubscriptionId $SubscriptionId -Body @{ workspaceId=$workspaceId } | Out-Null
    }
    $state.environments.$environment | Add-Member -NotePropertyName release_stage_id -NotePropertyValue $stage[0].id -Force
    Write-Output ('Verified release stage: stage_' + $environment)
}
$state | Add-Member -NotePropertyName deployment_pipeline_id -NotePropertyValue $pipeline.id -Force
$state | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $StatePath -Encoding utf8
Write-Output 'Native release pipeline is configured. No content deployment is performed.'
