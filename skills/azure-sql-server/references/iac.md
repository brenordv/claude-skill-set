# Azure SQL: infrastructure as code

Companion to `azure-sql-server/SKILL.md`.

Both templates create the server with Microsoft Entra-only authentication and public network access disabled, and a private endpoint (group ID `sqlServer`) that clients reach it through. The endpoint takes two IDs you must already have: a subnet in the clients' virtual network, and a private DNS zone named `privatelink.database.windows.net` linked to that network ([zone names](https://learn.microsoft.com/azure/private-link/private-endpoint-dns)); the templates create neither. The endpoint must be in the same region and subscription as the virtual network ([private endpoint overview](https://learn.microsoft.com/azure/private-link/private-endpoint-overview)). Clients keep `<server>.database.windows.net` in their connection strings ([Private Link for Azure SQL Database](https://learn.microsoft.com/azure/azure-sql/database/private-endpoint-overview)). To check the setup, run `nslookup <server>.database.windows.net` from a machine in the network: it returns the endpoint's private IP address ([tutorial](https://learn.microsoft.com/azure/private-link/tutorial-private-endpoint-sql-portal)). The Bicep `administrators` block sets the admin on create and on update, but its `azureADOnlyAuthentication` flag applies only when the server is created; an existing server takes that setting through a `Microsoft.Sql/servers/azureADOnlyAuthentications` resource. If public access is enabled instead, add firewall rules for known IP ranges only, never the `0.0.0.0` rule.

## Bicep (recommended for Azure-native)

```bicep
param location string = resourceGroup().location
param serverName string
param databaseName string
param entraAdminLogin string
param entraAdminObjectId string
param privateEndpointSubnetId string
param privateDnsZoneId string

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

resource sqlPrivateEndpoint 'Microsoft.Network/privateEndpoints@2026-05-01' = {
  name: '${serverName}-pe'
  location: location
  properties: {
    subnet: {
      id: privateEndpointSubnetId
    }
    privateLinkServiceConnections: [
      {
        name: '${serverName}-sql'
        properties: {
          privateLinkServiceId: sqlServer.id
          groupIds: [
            'sqlServer'
          ]
        }
      }
    ]
  }
}

resource sqlPrivateDnsZoneGroup 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2026-05-01' = {
  parent: sqlPrivateEndpoint
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'sql'
        properties: {
          privateDnsZoneId: privateDnsZoneId
        }
      }
    ]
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

resource "azurerm_private_endpoint" "sql" {
  name                = "${var.server_name}-pe"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  subnet_id           = var.private_endpoint_subnet_id

  private_service_connection {
    name                           = "${var.server_name}-sql"
    private_connection_resource_id = azurerm_mssql_server.main.id
    subresource_names              = ["sqlServer"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "default"
    private_dns_zone_ids = [var.private_dns_zone_id]
  }
}
```
