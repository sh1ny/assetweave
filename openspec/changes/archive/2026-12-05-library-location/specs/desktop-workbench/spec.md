# Spec Delta

## ADDED Requirements

### Requirement: Receive the core library location result

The desktop app SHALL run the location check in its background core host before reading or writing library settings. The host SHALL report the canonical library path to the app. A refusal SHALL use the existing unavailable state with the core's path-free reason. Display of a non-blocking location warning belongs to the first-run wizard.

#### Scenario: Refuse a forbidden path on desktop startup
- **WHEN** the desktop core host opens a forbidden library path
- **THEN** the app receives the refusal from the background isolate and uses the existing unavailable state rather than showing an empty catalog

#### Scenario: Use the canonical path for desktop startup
- **WHEN** the desktop core host opens a permitted library using a path with redundant segments
- **THEN** the app receives the canonical library path and opens the project catalog
