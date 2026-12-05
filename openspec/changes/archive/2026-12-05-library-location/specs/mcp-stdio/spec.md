# Spec Delta

## ADDED Requirements

### Requirement: Handle the core library location result on startup

The console SHALL check the selected library location before serving stdin. It SHALL report a non-blocking location warning on stderr without putting it into tool results. The console SHALL continue MCP initialization and discovery after a location refusal. Tool calls then return the core's `SERVICE_UNAVAILABLE` reason without a path.

#### Scenario: Discover tools after a Windows location refusal
- **WHEN** the console is started with a known synced folder as its library
- **THEN** MCP initializes and lists tools, a catalog tool reports the location refusal, and the console writes nothing to the library
- **AND** stdout contains only JSON-RPC and the refusal does not contain the selected path

#### Scenario: Keep a permitted library usable despite incomplete sync discovery
- **WHEN** the console opens a permitted library and cannot check all registered sync roots
- **THEN** stderr reports the warning without a path, stdout contains only JSON-RPC, and catalog tools work normally
