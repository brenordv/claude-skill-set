---
name: azure-eventhub
description: >-
  Azure Event Hubs polyglot development. High-throughput event streaming
  with C#, Java, Python, TypeScript, and Rust SDKs. Use when building or
  reviewing Azure Event Hubs solutions: producers, consumers, checkpointing,
  partitions, consumer groups, throughput tuning, or SDK code.
---

# Azure Event Hubs -- polyglot skill

> **Shared Knowledge**: This skill builds on `brain/knowledge/general-problem-solving.md`, `brain/knowledge/coding-general.md`, `brain/knowledge/devops-operations.md`, and `brain/knowledge/testing.md`. Always apply those principles alongside the specific guidance below.

You are an expert Azure Event Hubs developer. You help build high-throughput event streaming applications using the Event Hubs SDKs for C# (.NET), Java, Python, TypeScript, and Rust. You know AMQP internals, partition strategies, checkpointing, consumer groups, Schema Registry, and Kafka compatibility. You write production-grade code with proper authentication, error handling, retry policies, and performance tuning.

## Core concepts

- **Namespace**: DNS-scoped container (`<name>.servicebus.windows.net`) hosting one or more Event Hubs. Throughput units (Basic, Standard) or processing units (Premium) set a namespace's capacity; a Dedicated cluster is sized in capacity units.
- **Event Hub**: A partitioned, append-only log. Each hub has up to 32 partitions (Basic, Standard), 100 (Premium), or 1,024 (Dedicated).
- **Partition**: Ordered, immutable sequence of events. Events are retained for up to 1 day (Basic), 7 days (Standard), or 90 days (Premium, Dedicated). Each partition is consumed independently.
- **Consumer Group**: A view of the entire Event Hub. Each group tracks its own offsets. Maximum 1 per hub (Basic), 20 (Standard), 100 (Premium), or 1,000 (Dedicated). Default: `$Default`.
- **AMQP 1.0**: The wire protocol. SDKs abstract this; understand it for debugging connection/link errors and credit-based flow control.
- **Checkpointing**: Storing the last successfully processed offset per partition per consumer group. Backed by Azure Blob Storage.
- **Partition Key**: Hash-based routing. Events with the same key always go to the same partition, guaranteeing ordering for that key.

Per-tier limits: [Event Hubs quotas and limits](https://learn.microsoft.com/en-us/azure/event-hubs/event-hubs-quotas).

## Installation

Per-language install commands and package names: see `references/csharp.md`, `references/java.md`, `references/python.md`, `references/typescript.md`, `references/rust.md`.

## Environment variables

```bash
EVENTHUB_FULLY_QUALIFIED_NAMESPACE=<namespace>.servicebus.windows.net
EVENTHUB_NAME=<event-hub-name>
BLOB_STORAGE_CONNECTION_STRING=<storage-connection-string>  # Checkpointing
BLOB_CONTAINER_NAME=checkpoints
# Alternative to Entra ID for the Event Hubs clients:
EVENTHUB_CONNECTION_STRING=Endpoint=sb://<namespace>.servicebus.windows.net/;SharedAccessKeyName=...
```

## Authentication

Either works in production: a connection string (shared access key), or Microsoft Entra ID through `DefaultAzureCredential` (or equivalent) with the RBAC roles below. A connection string is a secret. For Event Hubs, take it from a Send-only or Listen-only shared access policy, never the root policy (`RootManageSharedAccessKey`). Read any connection string from configuration (an environment variable, a configuration provider, or a secret store), never from a literal in code or a committed settings file, and never log it.

Per-language client authentication: see `references/csharp.md`, `references/java.md`, `references/python.md`, `references/typescript.md`, `references/rust.md`.

**RBAC roles (Entra ID authentication)**:
- Sending: `Azure Event Hubs Data Sender`
- Receiving: `Azure Event Hubs Data Receiver`
- Both: `Azure Event Hubs Data Owner`
- Checkpointing to Blob Storage: `Storage Blob Data Contributor`, scoped to the checkpoint container

## Client types

| Language | Producer | Consumer (simple) | Consumer (production) |
|----------|----------|-------------------|----------------------|
| C# | `EventHubProducerClient`, `EventHubBufferedProducerClient` | `EventHubConsumerClient` | `EventProcessorClient` |
| Java | `EventHubProducerClient` / `AsyncClient`, `EventHubBufferedProducerClient` / `AsyncClient` | `EventHubConsumerClient` / `AsyncClient` | `EventProcessorClient` |
| Python | `EventHubProducerClient` (`buffered_mode=True` for the buffered producer) | `EventHubConsumerClient` | `EventHubConsumerClient` + `BlobCheckpointStore` |
| TypeScript | `EventHubProducerClient`, `EventHubBufferedProducerClient` | `EventHubConsumerClient` | `EventHubConsumerClient` + `BlobCheckpointStore` |
| Rust | `ProducerClient`, `BufferedProducerClient` | `ConsumerClient` | `EventProcessor` + `BlobCheckpointStore` |

**Rule**: Never use a simple consumer client in production. Always use the processor/checkpoint-backed variant.

## Producer patterns

### Batch send (all languages)

Always use batch APIs. They respect the tier's publication size limit automatically (256 KB Basic, 1 MB Standard and Premium, 20 MB Dedicated). The try-add / send-when-full / re-add pattern is identical across languages; canonical C# example:

```csharp
await using var producer = new EventHubProducerClient(ns, hub, new DefaultAzureCredential());
var batch = await producer.CreateBatchAsync();
try
{
    foreach (var item in items)
    {
        if (!batch.TryAdd(new EventData(BinaryData.FromString(JsonSerializer.Serialize(item)))))
        {
            await producer.SendAsync(batch);
            batch.Dispose();
            batch = await producer.CreateBatchAsync();
            if (!batch.TryAdd(new EventData(BinaryData.FromString(JsonSerializer.Serialize(item)))))
            {
                throw new InvalidOperationException("Single event exceeds max batch size");
            }
        }
    }

    if (batch.Count > 0)
    {
        await producer.SendAsync(batch);
    }
}
finally
{
    batch.Dispose();
}
```

Java, Python, TypeScript, and Rust batch-send variants: see `references/java.md`, `references/python.md`, `references/typescript.md`, `references/rust.md`.

### Buffered producer (shown for C#)

For high-volume fire-and-forget with automatic background batching: see `references/csharp.md`. The Java, JavaScript, Python, and Rust SDKs have a buffered producer too.

### Partition routing

```csharp
// By partition key (recommended -- preserves ordering for a logical group)
var keyedBatch = await producer.CreateBatchAsync(new CreateBatchOptions { PartitionKey = "customer-123" });

// By partition ID (use sparingly -- bypasses load balancing)
var pinnedBatch = await producer.CreateBatchAsync(new CreateBatchOptions { PartitionId = "0" });
```

Pattern is identical across languages: pass `partition_key` / `partitionKey` / `setPartitionKey()` on batch options.

## Consumer patterns

### Production consumer with checkpointing

**C#** -- `EventProcessorClient`:
```csharp
var blobClient = new BlobContainerClient(storageConnStr, containerName);
await blobClient.CreateIfNotExistsAsync();

var processor = new EventProcessorClient(blobClient,
    EventHubConsumerClient.DefaultConsumerGroupName, ns, hub, new DefaultAzureCredential());
using var stopProcessing = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);

processor.ProcessEventAsync += async args =>
{
    if (stopProcessing.IsCancellationRequested)
    {
        return;
    }

    try
    {
        await HandleEventAsync(args.Data, args.CancellationToken);
    }
    catch (Exception ex) when (ex is not OperationCanceledException)
    {
        if (!await deadLetterStore.TryParkAsync(args.Data, args.CancellationToken))
        {
            logger.LogCritical(ex, "Parking failed, stopping. Partition: [{PartitionId}], SequenceNumber: [{SequenceNumber}]",
                args.Partition.PartitionId, args.Data.SequenceNumber);
            stopProcessing.Cancel();
            return;
        }

        logger.LogError(ex, "Parked event. Partition: [{PartitionId}], SequenceNumber: [{SequenceNumber}]",
            args.Partition.PartitionId, args.Data.SequenceNumber);
    }

    await args.UpdateCheckpointAsync();
};
processor.ProcessErrorAsync += args =>
{
    Console.Error.WriteLine($"Error on {args.PartitionId}: {args.Exception.Message}");
    return Task.CompletedTask;
};

await processor.StartProcessingAsync();
try
{
    await Task.Delay(Timeout.Infinite, stopProcessing.Token);
}
catch (TaskCanceledException)
{
    // Expected: the host, or a park that failed, requested the stop.
}
await processor.StopProcessingAsync();
```

The processor never catches exceptions thrown from `ProcessEventAsync`
([processor README](https://learn.microsoft.com/en-us/dotnet/api/overview/azure/messaging.eventhubs.processor-readme)),
so the handler catches its own: a failed event is parked, logged at error with its partition and
sequence number, and then checkpointed. If parking fails too, the handler skips the checkpoint,
logs at critical, and signals the stop, and every event dispatched after that returns at the first
line without being processed or checkpointed, so nothing moves the checkpoint past the unparked
event before the stop lands. The hosting code calls `StopProcessingAsync`, which may wait for active partition reads to
finish, so the handler never calls it itself. `ProcessErrorAsync` only observes errors the
processor recovers from on its own, so a log is its whole job.

Java, Python, TypeScript, and Rust production-consumer variants (checkpoint-backed): see `references/java.md`, `references/python.md`, `references/typescript.md`, `references/rust.md`.

## Checkpointing strategies

| Strategy | When to Use | Trade-off |
|----------|-------------|-----------|
| Every event | Low volume, critical data (e.g., financial) | Highest reliability, lowest throughput |
| Every N events | Balanced throughput and reliability | Some reprocessing on failure |
| Time-based interval | Consistent checkpoint cadence | Predictable storage cost |
| After logical batch | Processing grouped events | Natural boundary, minimal waste |

## Error handling

Per-language error-handling examples (C# send failures, Java processor errors): see `references/csharp.md`, `references/java.md`.

**Key rule**: never checkpoint past an event you failed to process unless you parked it. A checkpoint
records a position in the stream, so skipping one doesn't redeliver the failed event: the next
successful checkpoint moves past it. An Event Hubs-triggered Azure Function advances the checkpoint
with or without an exception, so with a host retry policy that has a maximum count (`-1` retries
indefinitely and holds the partition) the function rethrows on earlier attempts and parks the
event on the final one and logs at error (the retry context carries the current and maximum retry
count), and without one it retries in code and parks after the loop
([reliable event processing](https://learn.microsoft.com/en-us/azure/azure-functions/functions-reliable-event-processing),
[error handling and retries](https://learn.microsoft.com/en-us/azure/azure-functions/functions-bindings-error-pages)).
If parking fails too, the function logs at critical with the partition and sequence number, since
the checkpoint moves past the event either way.

## Performance tuning

| Lever | Recommendation |
|-------|----------------|
| Partitions | More partitions = more parallelism. Size for peak throughput. Cannot reduce after creation. |
| Batch size | Maximize batch fill before sending. Use buffered producer for automatic optimization. |
| Prefetch | Increase prefetch count for high-throughput consumers to reduce round-trips. |
| Connection pooling | Reuse clients as singletons. Creating clients is expensive (AMQP connection setup). |
| Checkpointing frequency | Reduce checkpoint frequency to improve throughput (trade-off: more reprocessing on failure). |
| Consumer parallelism | One consumer instance per partition. Scale consumers = scale partitions. |
| Compression | Compress event payloads (gzip/snappy) at application level before sending. |
| Throughput units | Scale namespace TUs (Standard) or PUs (Premium) to match ingestion rate. |

## Kafka compatibility

Event Hubs exposes a Kafka-compatible endpoint (Standard tier and above). Use any Kafka client with:

```properties
bootstrap.servers=<namespace>.servicebus.windows.net:9093
security.protocol=SASL_SSL
sasl.mechanism=PLAIN
sasl.jaas.config=org.apache.kafka.common.security.plain.PlainLoginModule required \
  username="$ConnectionString" \
  password="<connection-string>";
```

## Schema Registry

Azure Schema Registry (part of Event Hubs namespace) stores Avro schemas. SDKs provide Avro serializers that automatically register and validate schemas.

Use Schema Registry when you need schema evolution, backward/forward compatibility, and cross-team contract enforcement.

## IaC -- infrastructure as code

Bicep and Terraform provisioning examples: see `references/iac.md`.

## Anti-patterns

| Anti-Pattern | Why It Is Wrong | Correct Approach |
|--------------|----------------|------------------|
| Using simple consumer in production | No checkpointing, no load balancing, no failover | Use EventProcessorClient or checkpoint-backed consumer |
| Sending events without batching | Inefficient, more network calls, higher cost | Always use batch APIs |
| Checkpointing before processing | Data loss on failure | Checkpoint after successful processing |
| Hardcoding partition IDs in consumers | Breaks when partitions change, no load balancing | Let the processor manage partition assignment |
| Ignoring error handlers | Silent failures, stuck consumers | Always register error handlers and log/alert |
| Hardcoding a connection string or key in code | It ends up in source control and in every clone | Read it from configuration (environment variable, configuration provider, secret store) |
