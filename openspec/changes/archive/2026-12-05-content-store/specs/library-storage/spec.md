# Spec Delta

## ADDED Requirements

### Requirement: Refuse unsafe content roots at open

On Windows the core SHALL inspect the requested library directory before canonicalization and SHALL refuse a reparse point at that directory. It SHALL also refuse a reparse point or non-directory at `staging` or `artwork` in the canonical library. Refusal SHALL occur before SQLite opens or library data is changed and return path-free `SERVICE_UNAVAILABLE`. Missing store directories SHALL NOT block open. (PROF-8, SEC-3.)

#### Scenario: Open with unused or existing content roots
- **WHEN** a caller opens a permitted library with absent or ordinary content directories
- **THEN** the catalog opens normally

#### Scenario: Refuse an alias before opening its target
- **WHEN** the requested library itself is a Windows junction or symlink to a permitted folder
- **THEN** the core refuses it without creating or changing a catalog at the target

#### Scenario: Refuse an unsafe store directory
- **WHEN** either content root is a junction, symlink, other reparse point, or non-directory
- **THEN** the core refuses the library without following the entry or modifying its target
