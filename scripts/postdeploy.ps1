#!/usr/bin/env pwsh
# postdeploy.ps1
# Sends a POST to the local agent service to create a new agent version using the deployed container app resource ID.
# Requires Azure CLI (az) or Az PowerShell module to obtain an AAD token for audience "https://ai.azure.com".

# Get the container app resource ID from azd output
$resourceId = (azd env get-values | Select-String -Pattern 'SERVICE_API_RESOURCE_ID' | ForEach-Object { $_.Line.Split('=')[1].Trim() })
# Remove any surrounding quotes
$resourceId = $resourceId -replace '^"|"$', ''
if (-not $resourceId) {
    Write-Error "Could not find container app ARM resource ID in azd environment (SERVICE_API_RESOURCE_ID)."
    exit 1
}

# Grant Container Apps Contributor role on the deployed container app to the AI Foundry project's system-assigned identity
# AI Foundry project resource ID (can be overridden via AI_FOUNDRY_PROJECT_ID env var)
$aiFoundryProjectId = $env:AI_FOUNDRY_PROJECT_ID
if (-not $aiFoundryProjectId) {
    $aiFoundryProjectId = '/subscriptions/921496dc-987f-410f-bd57-426eb2611356/resourceGroups/agents-e2e-tests-eastus/providers/Microsoft.CognitiveServices/accounts/basicaccountjqqa/projects/e2e-tests'
}
Write-Host "Retrieving identity for AI Foundry project: $aiFoundryProjectId"
try {
    $identityJson = az resource show --ids $aiFoundryProjectId --query identity -o json 2>$null
    if (-not $identityJson) {
        Write-Warning "Could not retrieve AI Foundry project identity via 'az resource show'. Skipping role assignment."
    } else {
        $identity = $identityJson | ConvertFrom-Json
        $principalId = $identity.principalId
        if (-not $principalId) {
            Write-Warning "AI Foundry project does not have a system-assigned identity principalId. Skipping role assignment."
        } else {
            Write-Host "Found AI Foundry principalId: $principalId"
            Write-Host "Assigning 'Container Apps Contributor' role to principal on scope: $resourceId"
            try {
                az role assignment create --assignee-object-id $principalId --role "Container Apps Contributor" --scope $resourceId | Out-Null
                Write-Host "Role assignment created (or already exists)."
            } catch {
                Write-Warning "Failed to create role assignment: $($_.Exception.Message)"
            }
        }
    }
} catch {
    Write-Warning "Error while retrieving AI Foundry project identity: $($_.Exception.Message)"
}

# Acquire AAD token for audience https://ai.azure.com
$token = & az account get-access-token --resource "https://ai.azure.com" --query accessToken -o tsv 2>$null
if ($token) { $token = $token.Trim() }

if (-not $token) {
    try {
        $azToken = Get-AzAccessToken -ResourceUrl "https://ai.azure.com"
        $token = $azToken.Token
    } catch {
        Write-Error "Failed to obtain AAD access token. Install and sign in with Azure CLI or Az PowerShell module."
        exit 1
    }
}

# Endpoint URL (as requested)
$uri = "https://localhost:5001/agents/v2.0/subscriptions/921496dc-987f-410f-bd57-426eb2611356/resourceGroups/agents-e2e-tests-eastus/providers/Microsoft.MachineLearningServices/workspaces/basicaccountjqqa@e2e-tests@AML/agents/foo-daa3f46d-2cfa-4ccb-9ecc-c53ea91abe36/versions?api-version=2025-05-15-preview"

# Build payload
$bodyObject = @{
    description = "Test agent version description"
    definition = @{
        kind = "container_app_agent"
        container_app_resource_id = $resourceId
        api_format = "responses"
    }
}
$payload = $bodyObject | ConvertTo-Json -Depth 10

# Compute Content-Length (UTF8 bytes)
$contentBytes = [System.Text.Encoding]::UTF8.GetBytes($payload)
$contentLength = $contentBytes.Length

# Prepare headers
$headers = @{
    "accept-encoding" = "gzip, deflate, br"
    "accept" = "application/json"
    "authorization" = "Bearer $token"
    "content-type" = "application/json"
    "content-length" = $contentLength.ToString()
}

# (Optional) If the local server uses a self-signed certificate, uncomment the following line to skip validation:
# [System.Net.ServicePointManager]::ServerCertificateValidationCallback = { $true }

# Send request
try {
    # Print request information
    Write-Host "POST URL: $uri"
    Write-Host "Payload: $payload"
    # Headers are not printed to avoid leaking sensitive information
    
    $response = Invoke-RestMethod -Uri $uri -Method Post -Headers $headers -Body $payload
    Write-Host "POST completed. Response:"
    Write-Host (ConvertTo-Json $response -Depth 5)
} catch {
    Write-Error "POST failed: $($_.Exception.Message)"
    if ($_.Exception.Response -and ($_.Exception.Response.GetResponseStream())) {
        try {
            $reader = New-Object System.IO.StreamReader($_.Exception.Response.GetResponseStream())
            $respBody = $reader.ReadToEnd()
            Write-Host "Response body:"
            Write-Host $respBody
        } catch {}
    }
    exit 1
}