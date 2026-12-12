# Azure SQL: Infrastructure as Code

Companion to `azure-sql-server/SKILL.md`.

Both templates create the server with Microsoft Entra-only authentication and public network access disabled. Clients reach it through a private endpoint, which the templates leave out. The Bicep `administrators` block sets the admin on create and on update, but its `azureADOnlyAuthentication` flag applies only when the server is created; an existing server takes that setting through a `Microsoft.Sql/servers/azureADOnlyAuthentications` resource. If public access is enabled instead, add firewall rules for known IP ranges only, never the `0.0.0.0` rule.

## Bicep (Recommended for Azure-native)

```bicep
param location string = resourceGroup().location
param serverName string
param databaseName string
param entraAdminLogin string
param entraAdminObjectId string

resource sqlServer 'Microsoft.Sql/servers@2025-01-01' = {
  name: serverName
  location: location
  properties: {
    administrators: {
      administratorType: 'ActiveDirectory'
      principalType: 'Group'
      login: entraAdminLogin
      sid: entraAdminObjectId
      tenantId: subscription().tenantId
      azureADOnlyAuthentication: true
    }
    version: '12.0'
    minimalTlsVersion: '1.2'
    publicNetworkAccess: 'Disabled'
  }
}

resource sqlDatabase 'Microsoft.Sql/servers/databases@2025-01-01' = {
  parent: sqlServer
  name: databaseName
  location: location
  sku: {
    name: 'GP_Gen5_2'
    tier: 'GeneralPurpose'
  }
  properties: {
    collation: 'SQL_Latin1_General_CP1_CI_AS'
    maxSizeBytes: 34359738368 // 32 GB
    zoneRedundant: false
    requestedBackupStorageRedundancy: 'Local'
  }
}

output serverFqdn string = sqlServer.properties.fullyQualifiedDomainName
```

## Terraform

```hcl
resource "azurerm_mssql_server" "main" {
  name                          = var.server_name
  resource_group_name           = azurerm_resource_group.main.name
  location                      = azurerm_resource_group.main.location
  version                       = "12.0"
  minimum_tls_version           = "1.2"
  public_network_access_enabled = false

  azuread_administrator {
    login_username              = var.entra_admin_login
    object_id                   = var.entra_admin_object_id
    azuread_authentication_only = true
  }
}

resource "azurerm_mssql_database" "main" {
  name         = var.database_name
  server_id    = azurerm_mssql_server.main.id
  collation    = "SQL_Latin1_General_CP1_CI_AS"
  max_size_gb  = 32
  sku_name     = "GP_Gen5_2"
  zone_redundant = false
  storage_account_type = "Local"
}
```
