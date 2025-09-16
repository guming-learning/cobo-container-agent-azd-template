param name string
param location string = resourceGroup().location
param tags object = {}

param deploymentName string = 'gpt-4o'
param modelName string = 'gpt-4o'
param modelVersion string = '2024-05-13'
param modelFormat string = 'OpenAI'
param deploymentSku string = 'GlobalStandard'
param deploymentCapacity int = 30

resource aiFoundry 'Microsoft.CognitiveServices/accounts@2025-04-01-preview' = {
  name: '${name}-foundry'
  location: location
  kind: 'OpenAI'
  sku: {
    name: 'S0'
  }
  tags: tags
  properties: {
    apiProperties: {
      enableKeyAuth: true
    }
    publicNetworkAccess: 'Enabled'
  }
}

resource gpt4oDeployment 'Microsoft.CognitiveServices/accounts/deployments@2024-10-01' = {
  parent: aiFoundry
  name: deploymentName
  sku: {
    name: deploymentSku
    capacity: deploymentCapacity
  }
  properties: {
    model: {
      name: modelName
      format: modelFormat
      version: modelVersion
    }
  }
}

output endpoint string = aiFoundry.properties.endpoint
output deploymentName string = gpt4oDeployment.name
output modelName string = modelName
output modelVersion string = modelVersion
output apiKey string = listKeys(aiFoundry.id, '2023-05-01').key1
