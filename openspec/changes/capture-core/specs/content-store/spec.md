# Content store delta

## ADDED Requirements

### Requirement: Stage a member against pre-hashed bytes

The store SHALL consume asynchronously read chunks and enforce the expected byte count, per-member limit and remaining aggregate budget before writing each chunk. It SHALL complete a staged member only when the final count and SHA-256 match the pre-hash. A stalled read SHALL stop the copy and leave incomplete staging in place without publishing it.

#### Scenario: Write and flush a matching member
- **WHEN** the copy delivers the expected bytes and digest within the remaining budgets
- **THEN** the staged member is complete and can be published by capture

#### Scenario: Refuse the first chunk that crosses a budget
- **WHEN** the next source chunk would exceed the expected count or the remaining member or aggregate budget
- **THEN** the store writes none of that chunk, returns `INCOMPLETE_CAPTURE`, and leaves staging unpublished

#### Scenario: Retain staging when a copy read stalls
- **WHEN** a source read is pending during staging and the source-read deadline expires
- **THEN** the store stops receiving bytes, returns `INCOMPLETE_CAPTURE`, and leaves the incomplete staging without publishing
- **AND** data delivered after the deadline never enters staging

## MODIFIED Requirements

### Requirement: Reconcile without repairing

The store SHALL report incomplete staging (including leftover reservations), published orphans, and unavailable registered content. It SHALL use caller-supplied registration facts. For registered content it SHALL check identity, manifest validity, the registered fingerprint, member safety, presence, and size without hashing members. It SHALL NOT follow links or modify the library.

#### Scenario: Report a mix of healthy and unavailable content
- **WHEN** the caller supplies registered artifacts and the library holds intact registered content, unavailable registered content, incomplete staging, reservations, and unregistered artwork
- **THEN** the report lists only incomplete staging and reservations, unregistered artwork, and unavailable registered content in their respective categories
- **AND** the walk leaves the filesystem and catalog unchanged

#### Scenario: An orphan and its leftover reservation
- **WHEN** a published directory is unregistered and its reservation also remains
- **THEN** the report contains one published orphan and one incomplete staging entry for the reservation

#### Scenario: Keep names for unreadable or unknown entries
- **WHEN** an unregistered artwork directory has a non-UUID name, a linked directory, or no valid manifest
- **THEN** it is reported without an operation ID and its contents are not followed through a link
- **AND** a valid manifest is the only source of a published orphan's operation ID

#### Scenario: A same-size edit needs a digest check
- **WHEN** a registered member's contents change without changing its size
- **THEN** reconciliation does not report it on that basis alone
- **AND** explicit verification and original reads refuse it

#### Scenario: Refuse a valid manifest that differs from the receipt
- **WHEN** an artifact's published manifest has the expected operation ID but a valid fingerprint different from the one in its receipt
- **THEN** reconciliation reports unavailable registered content without hashing members or trying to repair the manifest
