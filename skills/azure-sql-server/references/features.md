# Azure SQL: partitioning, temporal tables, JSON

Companion to `azure-sql-server/SKILL.md` (Query optimization).

## Partitioning

```sql
-- Create partition function and scheme
CREATE PARTITION FUNCTION pf_OrderDate (DATETIMEOFFSET)
AS RANGE RIGHT FOR VALUES ('2024-01-01', '2025-01-01', '2026-01-01');

CREATE PARTITION SCHEME ps_OrderDate
AS PARTITION pf_OrderDate ALL TO ([PRIMARY]);

-- Create partitioned table. A unique index partitioned with the table carries the partitioning
-- column in its key, so this key is unique on the pair, not on OrderId alone.
CREATE TABLE dbo.SalesOrder (
    OrderId BIGINT IDENTITY NOT NULL,
    OrderDate DATETIMEOFFSET NOT NULL,
    CustomerId INT NOT NULL,
    TotalAmount DECIMAL(12,2) NOT NULL,
    CONSTRAINT PK_SalesOrder PRIMARY KEY NONCLUSTERED (OrderId, OrderDate)
) ON ps_OrderDate(OrderDate);

-- Clustered index on partition key for partition elimination
CREATE CLUSTERED INDEX CIX_SalesOrder_OrderDate ON dbo.SalesOrder(OrderDate)
ON ps_OrderDate(OrderDate);
```

## Temporal tables

```sql
CREATE TABLE dbo.Product (
    ProductId INT PRIMARY KEY,
    Name NVARCHAR(100) NOT NULL,
    Price DECIMAL(10,2) NOT NULL,
    ValidFrom DATETIME2 GENERATED ALWAYS AS ROW START NOT NULL,
    ValidTo DATETIME2 GENERATED ALWAYS AS ROW END NOT NULL,
    PERIOD FOR SYSTEM_TIME (ValidFrom, ValidTo)
) WITH (SYSTEM_VERSIONING = ON (HISTORY_TABLE = dbo.ProductHistory));

-- Query historical data
SELECT ProductId, Name, Price FROM dbo.Product FOR SYSTEM_TIME AS OF '2025-06-15T00:00:00';
SELECT ProductId, Name, Price, ValidFrom, ValidTo FROM dbo.Product FOR SYSTEM_TIME BETWEEN '2025-01-01' AND '2025-12-31';
```

## JSON support

```sql
-- Store and query JSON
SELECT OrderId, JSON_VALUE(Metadata, '$.source') AS Source,
    JSON_QUERY(Metadata, '$.items') AS Items
FROM dbo.SalesOrder
WHERE ISJSON(Metadata) = 1
  AND JSON_VALUE(Metadata, '$.priority') = 'high';

-- Computed column for indexing JSON properties
ALTER TABLE dbo.SalesOrder
ADD Source AS JSON_VALUE(Metadata, '$.source');

CREATE INDEX IX_SalesOrder_Source ON dbo.SalesOrder(Source);

-- OPENJSON for shredding JSON arrays
SELECT o.OrderId, item.ProductName, item.Quantity
FROM dbo.SalesOrder o
CROSS APPLY OPENJSON(o.Metadata, '$.items')
    WITH (ProductName NVARCHAR(100), Quantity INT) AS item;
```
