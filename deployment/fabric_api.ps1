$ErrorActionPreference = 'Stop'
$script:FabricToken = $null
$script:FabricTokenExpires = [DateTimeOffset]::MinValue

function ConvertTo-FabricOperationUrl {
    param([Parameter(Mandatory)][string]$Location)
    $uri = [Uri]::new([Uri]'https://api.fabric.microsoft.com', $Location)
    if ($uri.AbsolutePath -notmatch '^/v1/(operations|workspaces)/') {
        throw 'Fabric returns an unexpected operation path.'
    }
    # Keep authentication on the public API origin even when a response names a regional host.
    return 'https://api.fabric.microsoft.com' + $uri.PathAndQuery
}

function Invoke-FabricRequest {
    <#
    .SYNOPSIS
    Calls the supported Fabric API with the signed-in project account.
    #>
    param(
        [Parameter(Mandatory)][string]$Path,
        [ValidateSet('GET','POST','PATCH','DELETE')][string]$Method = 'GET',
        [object]$Body,
        [Parameter(Mandatory)][string]$SubscriptionId,
        [switch]$NoWait,
        [switch]$NoResult
    )

    if ($script:FabricTokenExpires -lt [DateTimeOffset]::UtcNow.AddMinutes(5)) {
        $tokenJson = & az account get-access-token --subscription $SubscriptionId --resource 'https://api.fabric.microsoft.com' --output json
        if ($LASTEXITCODE -ne 0) { throw 'Fabric token acquisition fails. Inspect the preceding account or connectivity error before retrying.' }
        $token = $tokenJson | ConvertFrom-Json
        $script:FabricToken = $token.accessToken
        $script:FabricTokenExpires = [DateTimeOffset]::FromUnixTimeSeconds([long]$token.expires_on)
    }

    $uri = if ($Path.StartsWith('https://api.fabric.microsoft.com/')) { $Path } else { 'https://api.fabric.microsoft.com/v1/' + $Path.TrimStart('/') }
    if (-not $uri.StartsWith('https://api.fabric.microsoft.com/')) { throw 'Only the official Fabric API is allowed.' }
    $arguments = @{
        Uri = $uri
        Method = $Method
        Headers = @{ Authorization = 'Bearer ' + $script:FabricToken }
        ContentType = 'application/json'
        TimeoutSec = 120
    }
    if ($null -ne $Body) { $arguments.Body = $Body | ConvertTo-Json -Depth 100 -Compress }
    $response = Invoke-WebRequest @arguments
    if ($response.StatusCode -eq 202 -and -not $NoWait) {
        $location = ConvertTo-FabricOperationUrl -Location ([string](@($response.Headers['Location'])[0]))
        $deadline = [DateTimeOffset]::UtcNow.AddMinutes(20)
        do {
            $wait = if ($response.Headers['Retry-After']) { [int](@($response.Headers['Retry-After'])[0]) } else { 10 }
            Start-Sleep -Seconds ([Math]::Max(2, $wait))
            $response = Invoke-WebRequest -Uri $location -Headers $arguments.Headers -TimeoutSec 120
            $operation = $response.Content | ConvertFrom-Json
            if ($operation.status -eq 'Failed') { throw ('Fabric operation fails: ' + ($operation.error | ConvertTo-Json -Depth 15 -Compress)) }
            if ([DateTimeOffset]::UtcNow -gt $deadline) { throw ('Fabric operation exceeds the wait limit. Inspect: ' + $location) }
        } while ($operation.status -ne 'Succeeded')
        if ($NoResult) { return $operation }
        $response = Invoke-WebRequest -Uri ($location.TrimEnd('/') + '/result') -Headers $arguments.Headers -TimeoutSec 120
    }
    if ($NoWait) {
        return [pscustomobject]@{
            StatusCode = [int]$response.StatusCode
            Location = ConvertTo-FabricOperationUrl -Location ([string](@($response.Headers['Location'])[0]))
            RetryAfter = if ($response.Headers['Retry-After']) { [int](@($response.Headers['Retry-After'])[0]) } else { 30 }
            Content = $response.Content
        }
    }
    if ($response.Content) { return ($response.Content | ConvertFrom-Json) }
}

function Get-FabricCollection {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$SubscriptionId
    )
    $next = $Path
    while ($next) {
        $page = Invoke-FabricRequest -Path $next -SubscriptionId $SubscriptionId
        foreach ($item in $page.value) { Write-Output $item }
        $next = $page.continuationUri
    }
}
