// The leading number matches the schema migration version in ADR-025.
// ignore_for_file: file_names

/// Capture supplies the `artifacts` parent table. Until then, candidates are
/// empty; slots can be created with no selection and the foreign key is intact.
const schemaV2 = r'''
CREATE TABLE assets (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id),
  name TEXT NOT NULL CHECK (length(trim(name)) > 0),
  notes TEXT NOT NULL DEFAULT '',
  stage TEXT,
  revision INTEGER NOT NULL DEFAULT 1 CHECK (revision > 0),
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  UNIQUE (id, project_id)
) STRICT;
CREATE INDEX assets_name ON assets (name, id);
CREATE INDEX assets_project_name ON assets (project_id, name, id);

CREATE TABLE asset_revisions (
  asset_id TEXT NOT NULL REFERENCES assets(id),
  revision INTEGER NOT NULL CHECK (revision > 0),
  name TEXT NOT NULL,
  notes TEXT NOT NULL,
  stage TEXT,
  audit_event_id INTEGER NOT NULL UNIQUE
    REFERENCES audit_events(id) DEFERRABLE INITIALLY DEFERRED,
  PRIMARY KEY (asset_id, revision)
) STRICT;

CREATE TABLE slots (
  id TEXT PRIMARY KEY,
  asset_id TEXT NOT NULL REFERENCES assets(id),
  name TEXT NOT NULL CHECK (length(trim(name)) > 0),
  normalized_name TEXT NOT NULL CHECK (length(normalized_name) > 0),
  notes TEXT NOT NULL DEFAULT '',
  selected_candidate_id TEXT,
  revision INTEGER NOT NULL DEFAULT 1 CHECK (revision > 0),
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  UNIQUE (asset_id, normalized_name),
  UNIQUE (id, asset_id),
  FOREIGN KEY (selected_candidate_id, id) REFERENCES candidates(id, slot_id)
    DEFERRABLE INITIALLY DEFERRED
) STRICT;
CREATE INDEX slots_asset_name ON slots (asset_id, name, id);

CREATE TABLE candidates (
  id TEXT PRIMARY KEY,
  slot_id TEXT NOT NULL REFERENCES slots(id),
  artifact_id TEXT NOT NULL REFERENCES artifacts(id),
  review_state TEXT NOT NULL DEFAULT 'unreviewed'
    CHECK (review_state IN ('unreviewed', 'reviewed-undecided', 'approved', 'rejected')),
  hidden INTEGER NOT NULL DEFAULT 0 CHECK (hidden IN (0, 1)),
  revision INTEGER NOT NULL DEFAULT 1 CHECK (revision > 0),
  placed_at TEXT NOT NULL,
  UNIQUE (id, slot_id),
  UNIQUE (id, artifact_id)
) STRICT;
CREATE UNIQUE INDEX candidates_placement ON candidates (slot_id, artifact_id);
CREATE INDEX candidates_slot_order ON candidates (slot_id, placed_at, id);

CREATE TABLE slot_revisions (
  slot_id TEXT NOT NULL REFERENCES slots(id),
  revision INTEGER NOT NULL CHECK (revision > 0),
  name TEXT NOT NULL,
  normalized_name TEXT NOT NULL,
  notes TEXT NOT NULL,
  selected_candidate_id TEXT,
  audit_event_id INTEGER NOT NULL UNIQUE
    REFERENCES audit_events(id) DEFERRABLE INITIALLY DEFERRED,
  PRIMARY KEY (slot_id, revision),
  FOREIGN KEY (selected_candidate_id, slot_id) REFERENCES candidates(id, slot_id)
) STRICT;

CREATE TABLE candidate_revisions (
  candidate_id TEXT NOT NULL REFERENCES candidates(id),
  revision INTEGER NOT NULL CHECK (revision > 0),
  review_state TEXT NOT NULL
    CHECK (review_state IN ('unreviewed', 'reviewed-undecided', 'approved', 'rejected')),
  hidden INTEGER NOT NULL CHECK (hidden IN (0, 1)),
  audit_event_id INTEGER NOT NULL UNIQUE
    REFERENCES audit_events(id) DEFERRABLE INITIALLY DEFERRED,
  PRIMARY KEY (candidate_id, revision)
) STRICT;

-- REPLACE may bypass DELETE triggers when recursive_triggers is off.
CREATE TRIGGER assets_no_replace BEFORE INSERT ON assets
WHEN EXISTS (SELECT 1 FROM assets WHERE id = NEW.id)
BEGIN SELECT RAISE(ABORT, 'Assets cannot be replaced.'); END;
CREATE TRIGGER assets_keep_identity BEFORE UPDATE OF id, project_id, created_at ON assets
WHEN NEW.id IS NOT OLD.id OR NEW.project_id IS NOT OLD.project_id
  OR NEW.created_at IS NOT OLD.created_at
BEGIN SELECT RAISE(ABORT, 'Asset identity is immutable.'); END;
CREATE TRIGGER assets_no_delete BEFORE DELETE ON assets
BEGIN SELECT RAISE(ABORT, 'Assets cannot be purged.'); END;

CREATE TRIGGER slots_no_replace BEFORE INSERT ON slots
WHEN EXISTS (SELECT 1 FROM slots WHERE id = NEW.id)
  OR EXISTS (SELECT 1 FROM slots WHERE asset_id = NEW.asset_id
             AND normalized_name = NEW.normalized_name)
BEGIN SELECT RAISE(ABORT, 'Slots cannot be replaced.'); END;
CREATE TRIGGER slots_keep_identity BEFORE UPDATE OF id, asset_id, created_at ON slots
WHEN NEW.id IS NOT OLD.id OR NEW.asset_id IS NOT OLD.asset_id
  OR NEW.created_at IS NOT OLD.created_at
BEGIN SELECT RAISE(ABORT, 'Slot identity is immutable.'); END;
CREATE TRIGGER slots_no_replace_name BEFORE UPDATE OF normalized_name ON slots
WHEN NEW.normalized_name IS NOT OLD.normalized_name
  AND EXISTS (SELECT 1 FROM slots WHERE asset_id = OLD.asset_id
              AND normalized_name = NEW.normalized_name)
BEGIN SELECT RAISE(ABORT, 'Slots cannot be replaced.'); END;
CREATE TRIGGER slots_no_delete BEFORE DELETE ON slots
BEGIN SELECT RAISE(ABORT, 'Slots cannot be purged.'); END;

CREATE TRIGGER candidates_no_replace BEFORE INSERT ON candidates
WHEN EXISTS (SELECT 1 FROM candidates WHERE id = NEW.id)
  OR EXISTS (SELECT 1 FROM candidates WHERE slot_id = NEW.slot_id
             AND artifact_id = NEW.artifact_id)
BEGIN SELECT RAISE(ABORT, 'Candidates cannot be replaced.'); END;
CREATE TRIGGER candidates_keep_identity BEFORE UPDATE OF id, slot_id, artifact_id, placed_at ON candidates
WHEN NEW.id IS NOT OLD.id OR NEW.slot_id IS NOT OLD.slot_id
  OR NEW.artifact_id IS NOT OLD.artifact_id OR NEW.placed_at IS NOT OLD.placed_at
BEGIN SELECT RAISE(ABORT, 'Candidate placement is immutable.'); END;
CREATE TRIGGER candidates_no_delete BEFORE DELETE ON candidates
BEGIN SELECT RAISE(ABORT, 'Candidates cannot be purged.'); END;

CREATE TRIGGER asset_revisions_no_replace BEFORE INSERT ON asset_revisions
WHEN EXISTS (SELECT 1 FROM asset_revisions
             WHERE asset_id = NEW.asset_id AND revision = NEW.revision)
  OR EXISTS (SELECT 1 FROM asset_revisions WHERE audit_event_id = NEW.audit_event_id)
BEGIN SELECT RAISE(ABORT, 'Asset history is immutable.'); END;
CREATE TRIGGER asset_revisions_no_update BEFORE UPDATE ON asset_revisions
BEGIN SELECT RAISE(ABORT, 'Asset history is immutable.'); END;
CREATE TRIGGER asset_revisions_no_delete BEFORE DELETE ON asset_revisions
BEGIN SELECT RAISE(ABORT, 'Asset history is immutable.'); END;

CREATE TRIGGER slot_revisions_no_replace BEFORE INSERT ON slot_revisions
WHEN EXISTS (SELECT 1 FROM slot_revisions
             WHERE slot_id = NEW.slot_id AND revision = NEW.revision)
  OR EXISTS (SELECT 1 FROM slot_revisions WHERE audit_event_id = NEW.audit_event_id)
BEGIN SELECT RAISE(ABORT, 'Slot history is immutable.'); END;
CREATE TRIGGER slot_revisions_no_update BEFORE UPDATE ON slot_revisions
BEGIN SELECT RAISE(ABORT, 'Slot history is immutable.'); END;
CREATE TRIGGER slot_revisions_no_delete BEFORE DELETE ON slot_revisions
BEGIN SELECT RAISE(ABORT, 'Slot history is immutable.'); END;

CREATE TRIGGER candidate_revisions_no_replace BEFORE INSERT ON candidate_revisions
WHEN EXISTS (SELECT 1 FROM candidate_revisions
             WHERE candidate_id = NEW.candidate_id AND revision = NEW.revision)
  OR EXISTS (SELECT 1 FROM candidate_revisions WHERE audit_event_id = NEW.audit_event_id)
BEGIN SELECT RAISE(ABORT, 'Candidate history is immutable.'); END;
CREATE TRIGGER candidate_revisions_no_update BEFORE UPDATE ON candidate_revisions
BEGIN SELECT RAISE(ABORT, 'Candidate history is immutable.'); END;
CREATE TRIGGER candidate_revisions_no_delete BEFORE DELETE ON candidate_revisions
BEGIN SELECT RAISE(ABORT, 'Candidate history is immutable.'); END;
''';
