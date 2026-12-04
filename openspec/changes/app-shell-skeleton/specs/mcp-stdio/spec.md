# MCP stdio delta

## MODIFIED Requirements

### Requirement: Return project data and errors in MCP results

The tools SHALL use the `project-catalog` records, page rules, and validation. `catalog_projects` takes `limit` and `cursor` and returns the core's `(lower(name), name, id)` order; `catalog_project` takes `projectId`; `catalog_create_project` takes `name` and optional `notes`. Successful results SHALL place the returned value in `structuredContent.data` and serialize that value as text. Tool failures SHALL set `isError: true` and put the core error object in `structuredContent.error` and in text.

#### Scenario: Read projects across the process boundary
- **WHEN** the app channel creates a project and the MCP child lists or gets it, and the child then creates another project
- **THEN** the child reads the first project and the app connection reads the second without reopening its library
- **AND** the child's project creation is recorded with the agent actor

#### Scenario: Continue a page after another process writes
- **WHEN** a client requests a project page and then uses its cursor after another connection inserts a mixed-case project after its position under the core's project order
- **THEN** the next page includes the new project when it reaches that position without invalidating the cursor

#### Scenario: Return a missing project or bad cursor as a tool error
- **WHEN** a caller requests a valid but unknown project ID or supplies an invalid continuation cursor
- **THEN** the tool returns `NOT_FOUND` or `INVALID_REQUEST`, respectively, with the same error object in text and `structuredContent.error`
