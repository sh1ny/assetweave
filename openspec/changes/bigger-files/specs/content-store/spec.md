## MODIFIED Requirements

### Requirement: Exclusively stage content by artifact

The store SHALL keep each artifact under its canonical UUID without deduplicating equal bytes. It SHALL exclusively create the staging directory, the `operation.json` marker, `NNNN.bin` members numbered from zero, and `manifest.json`. It SHALL flush each new file and inherit directory permissions under ADR-010. It SHALL NOT overwrite a staged file. Only a full-drive or quota failure SHALL trigger removal of the failing attempt's own unpublished stage. (CS-1 through CS-3, CS-7.)

#### Scenario: Stage two artifacts with equal bytes
- **WHEN** two operations stage separate artifact IDs with the same bytes
- **THEN** each gets its own directory, operation marker, and ordered members
- **AND** the written count and SHA-256 describe the bytes copied, independently of the source file

#### Scenario: Existing staging is evidence
- **WHEN** a caller attempts to create a stage or member that already exists
- **THEN** the store refuses and the existing files remain unchanged

#### Scenario: Remove just this interrupted copy
- **WHEN** the drive fills or a quota runs out after this attempt creates its stage but before publication
- **THEN** the store closes its writes and removes only that stage and its own files, including the incomplete member
- **AND** sources, older stages even for the same operation ID, other operations and published artwork remain untouched

#### Scenario: Leave evidence when removal fails
- **WHEN** an unexpected entry, unsafe path or deletion failure prevents safe removal
- **THEN** the original full-drive error reaches the caller and recovery reports the remaining stage without repairing it
- **AND** a same-ID retry that needs to copy uses a fresh stage after checking space and never reuses or removes the earlier one
