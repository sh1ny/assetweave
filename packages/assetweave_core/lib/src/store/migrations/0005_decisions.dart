// The leading number matches the schema migration version in ADR-025.
// ignore_for_file: file_names

/// The decision tables have no clip or playback columns or composite clip
/// keys. Adding them later must preserve the populated, immutable history.
const schemaV5 = r'''
CREATE TABLE candidate_reviews (
  id TEXT PRIMARY KEY,
  candidate_id TEXT NOT NULL,
  artifact_id TEXT NOT NULL,
  revision INTEGER NOT NULL CHECK (revision > 1),
  previous_state TEXT NOT NULL
    CHECK (previous_state IN ('unreviewed', 'reviewed-undecided', 'approved', 'rejected')),
  next_state TEXT NOT NULL
    CHECK (next_state IN ('unreviewed', 'reviewed-undecided', 'approved', 'rejected')),
  selection_disposition TEXT CHECK (selection_disposition IN ('keep', 'clear', 'replace')),
  authority_id TEXT NOT NULL REFERENCES authorities(id),
  audit_event_id INTEGER NOT NULL UNIQUE
    REFERENCES audit_events(id) DEFERRABLE INITIALLY DEFERRED,
  UNIQUE (candidate_id, revision),
  CHECK (selection_disposition IS NULL OR next_state = 'rejected'),
  FOREIGN KEY (candidate_id, artifact_id) REFERENCES candidates(id, artifact_id),
  FOREIGN KEY (candidate_id, revision) REFERENCES candidate_revisions(candidate_id, revision)
) STRICT;

CREATE TABLE slot_selections (
  id TEXT PRIMARY KEY,
  slot_id TEXT NOT NULL,
  revision INTEGER NOT NULL CHECK (revision > 1),
  previous_candidate_id TEXT,
  next_candidate_id TEXT,
  authority_id TEXT NOT NULL REFERENCES authorities(id),
  audit_event_id INTEGER NOT NULL UNIQUE
    REFERENCES audit_events(id) DEFERRABLE INITIALLY DEFERRED,
  UNIQUE (slot_id, revision),
  FOREIGN KEY (slot_id, revision) REFERENCES slot_revisions(slot_id, revision),
  FOREIGN KEY (previous_candidate_id, slot_id) REFERENCES candidates(id, slot_id),
  FOREIGN KEY (next_candidate_id, slot_id) REFERENCES candidates(id, slot_id)
) STRICT;

CREATE TABLE asset_stage_decisions (
  id TEXT PRIMARY KEY,
  asset_id TEXT NOT NULL,
  revision INTEGER NOT NULL CHECK (revision > 1),
  previous_stage TEXT,
  next_stage TEXT,
  authority_id TEXT NOT NULL REFERENCES authorities(id),
  audit_event_id INTEGER NOT NULL UNIQUE
    REFERENCES audit_events(id) DEFERRABLE INITIALLY DEFERRED,
  UNIQUE (asset_id, revision),
  FOREIGN KEY (asset_id, revision) REFERENCES asset_revisions(asset_id, revision)
) STRICT;

-- Guard conflicting inserts: REPLACE can bypass DELETE triggers.
CREATE TRIGGER candidate_reviews_no_replace BEFORE INSERT ON candidate_reviews
WHEN EXISTS (SELECT 1 FROM candidate_reviews WHERE id = NEW.id)
  OR EXISTS (SELECT 1 FROM candidate_reviews WHERE candidate_id = NEW.candidate_id
             AND revision = NEW.revision)
  OR EXISTS (SELECT 1 FROM candidate_reviews WHERE audit_event_id = NEW.audit_event_id)
BEGIN SELECT RAISE(ABORT, 'Review history is immutable.'); END;
CREATE TRIGGER candidate_reviews_no_update BEFORE UPDATE ON candidate_reviews
BEGIN SELECT RAISE(ABORT, 'Review history is immutable.'); END;
CREATE TRIGGER candidate_reviews_no_delete BEFORE DELETE ON candidate_reviews
BEGIN SELECT RAISE(ABORT, 'Review history is immutable.'); END;

CREATE TRIGGER slot_selections_no_replace BEFORE INSERT ON slot_selections
WHEN EXISTS (SELECT 1 FROM slot_selections WHERE id = NEW.id)
  OR EXISTS (SELECT 1 FROM slot_selections WHERE slot_id = NEW.slot_id
             AND revision = NEW.revision)
  OR EXISTS (SELECT 1 FROM slot_selections WHERE audit_event_id = NEW.audit_event_id)
BEGIN SELECT RAISE(ABORT, 'Selection history is immutable.'); END;
CREATE TRIGGER slot_selections_no_update BEFORE UPDATE ON slot_selections
BEGIN SELECT RAISE(ABORT, 'Selection history is immutable.'); END;
CREATE TRIGGER slot_selections_no_delete BEFORE DELETE ON slot_selections
BEGIN SELECT RAISE(ABORT, 'Selection history is immutable.'); END;

CREATE TRIGGER asset_stage_decisions_no_replace BEFORE INSERT ON asset_stage_decisions
WHEN EXISTS (SELECT 1 FROM asset_stage_decisions WHERE id = NEW.id)
  OR EXISTS (SELECT 1 FROM asset_stage_decisions WHERE asset_id = NEW.asset_id
             AND revision = NEW.revision)
  OR EXISTS (SELECT 1 FROM asset_stage_decisions WHERE audit_event_id = NEW.audit_event_id)
BEGIN SELECT RAISE(ABORT, 'Stage history is immutable.'); END;
CREATE TRIGGER asset_stage_decisions_no_update BEFORE UPDATE ON asset_stage_decisions
BEGIN SELECT RAISE(ABORT, 'Stage history is immutable.'); END;
CREATE TRIGGER asset_stage_decisions_no_delete BEFORE DELETE ON asset_stage_decisions
BEGIN SELECT RAISE(ABORT, 'Stage history is immutable.'); END;
''';
