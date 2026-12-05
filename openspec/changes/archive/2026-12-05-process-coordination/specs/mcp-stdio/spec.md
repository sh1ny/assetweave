# MCP stdio delta

## ADDED Requirements

### Requirement: Share the library without desktop ownership

The MCP process SHALL NOT acquire or act on the desktop app lock. It SHALL use one library-open attempt for its lifetime.

#### Scenario: Serve while the desktop owns the library
- **WHEN** the app holds its lock and two MCP processes open the same compatible catalog
- **THEN** both consoles discover and call the catalog tools without stopping or focusing the app

#### Scenario: An MCP open fails while the app owns the library
- **WHEN** the app owns the library and the MCP startup cannot open its catalog
- **THEN** the MCP reports its own open failure without releasing the app lock or sending a focus request

## MODIFIED Requirements

### Requirement: Handle the core library location result on startup

The console SHALL check the selected location at startup. It SHALL report a non-blocking warning on stderr without putting it into tool results. MCP initialization and discovery SHALL NOT wait for migration. Tool calls SHALL use the result of the one open attempt, waiting if it is still pending. On a refusal they SHALL return the core's path-free `SERVICE_UNAVAILABLE` reason.

#### Scenario: Discover tools after a Windows location refusal
- **WHEN** the console is started with a known synced folder as its library
- **THEN** MCP initializes and lists tools, a catalog tool reports the location refusal, and the console writes nothing to the library
- **AND** stdout contains only JSON-RPC and the refusal does not contain the selected path

#### Scenario: Keep a permitted library usable despite incomplete sync discovery
- **WHEN** the console opens a permitted library and cannot check all registered sync roots
- **THEN** stderr reports the warning without a path, stdout contains only JSON-RPC, and catalog tools work normally

#### Scenario: Discover tools while the app initializes a fresh library
- **WHEN** the desktop holds the migration lock for a fresh library and MCP starts against that library
- **THEN** MCP initializes and lists tools while the desktop still holds the lock
- **AND** a catalog tool whose request arrives during migration returns catalog data after migration commits, without restarting MCP

#### Scenario: Discover tools when a migration wait expires
- **WHEN** the migration lock stays held until the MCP startup attempt reaches its deadline
- **THEN** MCP initialization and discovery succeed without waiting for the deadline, and a catalog tool returns a path-free `SERVICE_UNAVAILABLE` after it expires

#### Scenario: Serve discovery after a failed migration open
- **WHEN** an upgrade cannot open the library because another process has the catalog open
- **THEN** discovery succeeds, tool calls return the path-free upgrade refusal, and stdout contains only JSON-RPC
- **AND** after the other process exits, the refused console keeps returning the original error until restarted
