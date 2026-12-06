// The leading number matches the schema migration version in ADR-025.
// ignore_for_file: file_names

const schemaV3 = r'''
CREATE TABLE artifacts (
  id TEXT PRIMARY KEY,
  operation_id TEXT NOT NULL UNIQUE,
  project_id TEXT NOT NULL,
  asset_id TEXT NOT NULL,
  kind TEXT NOT NULL CHECK (length(trim(kind)) > 0),
  name TEXT NOT NULL CHECK (length(trim(name)) > 0),
  notes TEXT NOT NULL DEFAULT '',
  captured_at TEXT NOT NULL,
  recorded_by TEXT NOT NULL CHECK (recorded_by IN ('app', 'agent')),
  hidden INTEGER NOT NULL DEFAULT 0 CHECK (hidden IN (0, 1)),
  revision INTEGER NOT NULL DEFAULT 1 CHECK (revision > 0),
  UNIQUE (operation_id, id),
  FOREIGN KEY (asset_id, project_id) REFERENCES assets(id, project_id)
) STRICT;
CREATE INDEX artifacts_asset_capture ON artifacts (asset_id, captured_at DESC, id);
CREATE INDEX artifacts_visible_capture ON artifacts (asset_id, captured_at DESC, id)
  WHERE hidden = 0;
CREATE INDEX candidates_artifact ON candidates (artifact_id, id);

CREATE TABLE artifact_revisions (
  artifact_id TEXT NOT NULL REFERENCES artifacts(id),
  revision INTEGER NOT NULL CHECK (revision > 0),
  hidden INTEGER NOT NULL CHECK (hidden IN (0, 1)),
  audit_event_id INTEGER NOT NULL UNIQUE
    REFERENCES audit_events(id) DEFERRABLE INITIALLY DEFERRED,
  PRIMARY KEY (artifact_id, revision)
) STRICT;

CREATE TABLE content_members (
  artifact_id TEXT NOT NULL REFERENCES artifacts(id),
  ordinal INTEGER NOT NULL CHECK (ordinal BETWEEN 0 AND 127),
  source_name TEXT NOT NULL CHECK (length(source_name) > 0),
  byte_count INTEGER NOT NULL CHECK (byte_count BETWEEN 1 AND 33554432),
  sha256 TEXT NOT NULL CHECK (length(sha256) = 64 AND sha256 NOT GLOB '*[^0-9a-f]*'),
  media_type TEXT,
  PRIMARY KEY (artifact_id, ordinal),
  UNIQUE (artifact_id, source_name)
) STRICT;

CREATE TABLE capture_receipts (
  operation_id TEXT PRIMARY KEY,
  artifact_id TEXT NOT NULL UNIQUE,
  fingerprint TEXT NOT NULL CHECK (length(fingerprint) = 64 AND fingerprint NOT GLOB '*[^0-9a-f]*'),
  recorded_at TEXT NOT NULL,
  candidate_id TEXT,
  FOREIGN KEY (operation_id, artifact_id) REFERENCES artifacts(operation_id, id),
  FOREIGN KEY (candidate_id, artifact_id) REFERENCES candidates(id, artifact_id)
) STRICT;

CREATE TABLE provenance_assertions (
  id TEXT PRIMARY KEY,
  artifact_id TEXT NOT NULL REFERENCES artifacts(id),
  field TEXT NOT NULL CHECK (length(trim(field)) > 0),
  revision INTEGER NOT NULL CHECK (revision > 0),
  UNIQUE (artifact_id, field),
  FOREIGN KEY (id, revision) REFERENCES provenance_revisions(assertion_id, revision)
    DEFERRABLE INITIALLY DEFERRED
) STRICT;
CREATE TABLE provenance_revisions (
  id TEXT PRIMARY KEY,
  assertion_id TEXT NOT NULL REFERENCES provenance_assertions(id),
  revision INTEGER NOT NULL CHECK (revision > 0),
  state TEXT NOT NULL CHECK (state IN ('known', 'unknown', 'absent')),
  value_json TEXT CHECK (value_json IS NULL OR json_valid(value_json)),
  source_kind TEXT NOT NULL CHECK (length(trim(source_kind)) > 0),
  source_detail TEXT,
  audit_event_id INTEGER NOT NULL
    REFERENCES audit_events(id) DEFERRABLE INITIALLY DEFERRED,
  UNIQUE (assertion_id, revision),
  CHECK ((state = 'known') = (value_json IS NOT NULL))
) STRICT;

CREATE TABLE input_edges (
  id TEXT PRIMARY KEY,
  output_artifact_id TEXT NOT NULL REFERENCES artifacts(id),
  revision INTEGER NOT NULL CHECK (revision > 0),
  UNIQUE (id, output_artifact_id),
  FOREIGN KEY (id, revision) REFERENCES input_edge_revisions(edge_id, revision)
    DEFERRABLE INITIALLY DEFERRED
) STRICT;
CREATE INDEX input_edges_output ON input_edges (output_artifact_id, id);
CREATE TABLE input_edge_revisions (
  id TEXT PRIMARY KEY,
  edge_id TEXT NOT NULL,
  output_artifact_id TEXT NOT NULL,
  revision INTEGER NOT NULL CHECK (revision > 0),
  input_artifact_id TEXT NOT NULL REFERENCES artifacts(id),
  role TEXT,
  is_effective INTEGER NOT NULL CHECK (is_effective IN (0, 1)),
  audit_event_id INTEGER NOT NULL
    REFERENCES audit_events(id) DEFERRABLE INITIALLY DEFERRED,
  UNIQUE (edge_id, revision),
  FOREIGN KEY (edge_id, output_artifact_id) REFERENCES input_edges(id, output_artifact_id),
  CHECK (output_artifact_id <> input_artifact_id)
) STRICT;

-- A conflicting REPLACE can bypass the DELETE guard with recursive triggers off.
CREATE TRIGGER artifacts_no_replace BEFORE INSERT ON artifacts
WHEN EXISTS (SELECT 1 FROM artifacts WHERE id = NEW.id OR operation_id = NEW.operation_id)
BEGIN SELECT RAISE(ABORT, 'Artifacts cannot be replaced.'); END;
CREATE TRIGGER artifacts_keep_identity BEFORE UPDATE OF
  id, operation_id, project_id, asset_id, kind, name, notes, captured_at, recorded_by ON artifacts
BEGIN SELECT RAISE(ABORT, 'Artifact metadata is immutable.'); END;
CREATE TRIGGER artifacts_no_delete BEFORE DELETE ON artifacts
BEGIN SELECT RAISE(ABORT, 'Artifacts cannot be purged.'); END;

CREATE TRIGGER artifact_revisions_no_replace BEFORE INSERT ON artifact_revisions
WHEN EXISTS (SELECT 1 FROM artifact_revisions WHERE artifact_id = NEW.artifact_id AND revision = NEW.revision)
  OR EXISTS (SELECT 1 FROM artifact_revisions WHERE audit_event_id = NEW.audit_event_id)
BEGIN SELECT RAISE(ABORT, 'Artifact history is immutable.'); END;
CREATE TRIGGER artifact_revisions_no_update BEFORE UPDATE ON artifact_revisions
BEGIN SELECT RAISE(ABORT, 'Artifact history is immutable.'); END;
CREATE TRIGGER artifact_revisions_no_delete BEFORE DELETE ON artifact_revisions
BEGIN SELECT RAISE(ABORT, 'Artifact history is immutable.'); END;

CREATE TRIGGER content_members_no_replace BEFORE INSERT ON content_members
WHEN EXISTS (SELECT 1 FROM content_members WHERE artifact_id = NEW.artifact_id
  AND (ordinal = NEW.ordinal OR source_name = NEW.source_name))
BEGIN SELECT RAISE(ABORT, 'Captured members are immutable.'); END;
CREATE TRIGGER content_members_no_update BEFORE UPDATE ON content_members
BEGIN SELECT RAISE(ABORT, 'Captured members are immutable.'); END;
CREATE TRIGGER content_members_no_delete BEFORE DELETE ON content_members
BEGIN SELECT RAISE(ABORT, 'Captured members are immutable.'); END;

CREATE TRIGGER capture_receipts_no_replace BEFORE INSERT ON capture_receipts
WHEN EXISTS (SELECT 1 FROM capture_receipts WHERE operation_id = NEW.operation_id OR artifact_id = NEW.artifact_id)
BEGIN SELECT RAISE(ABORT, 'Capture receipts are immutable.'); END;
CREATE TRIGGER capture_receipts_no_update BEFORE UPDATE ON capture_receipts
BEGIN SELECT RAISE(ABORT, 'Capture receipts are immutable.'); END;
CREATE TRIGGER capture_receipts_no_delete BEFORE DELETE ON capture_receipts
BEGIN SELECT RAISE(ABORT, 'Capture receipts are immutable.'); END;

CREATE TRIGGER provenance_assertions_no_replace BEFORE INSERT ON provenance_assertions
WHEN EXISTS (SELECT 1 FROM provenance_assertions WHERE id = NEW.id
  OR (artifact_id = NEW.artifact_id AND field = NEW.field))
BEGIN SELECT RAISE(ABORT, 'Provenance assertions cannot be replaced.'); END;
CREATE TRIGGER provenance_assertions_keep_identity BEFORE UPDATE OF id, artifact_id, field ON provenance_assertions
BEGIN SELECT RAISE(ABORT, 'Provenance assertion identity is immutable.'); END;
CREATE TRIGGER provenance_assertions_no_delete BEFORE DELETE ON provenance_assertions
BEGIN SELECT RAISE(ABORT, 'Provenance assertions cannot be purged.'); END;

CREATE TRIGGER provenance_revisions_no_replace BEFORE INSERT ON provenance_revisions
WHEN EXISTS (SELECT 1 FROM provenance_revisions WHERE id = NEW.id
  OR (assertion_id = NEW.assertion_id AND revision = NEW.revision))
BEGIN SELECT RAISE(ABORT, 'Provenance history is immutable.'); END;
CREATE TRIGGER provenance_revisions_no_update BEFORE UPDATE ON provenance_revisions
BEGIN SELECT RAISE(ABORT, 'Provenance history is immutable.'); END;
CREATE TRIGGER provenance_revisions_no_delete BEFORE DELETE ON provenance_revisions
BEGIN SELECT RAISE(ABORT, 'Provenance history is immutable.'); END;

CREATE TRIGGER input_edges_no_replace BEFORE INSERT ON input_edges
WHEN EXISTS (SELECT 1 FROM input_edges WHERE id = NEW.id)
BEGIN SELECT RAISE(ABORT, 'Input edges cannot be replaced.'); END;
CREATE TRIGGER input_edges_keep_identity BEFORE UPDATE OF id, output_artifact_id ON input_edges
BEGIN SELECT RAISE(ABORT, 'Input edge identity is immutable.'); END;
CREATE TRIGGER input_edges_no_delete BEFORE DELETE ON input_edges
BEGIN SELECT RAISE(ABORT, 'Input edges cannot be purged.'); END;

CREATE TRIGGER input_edge_revisions_no_replace BEFORE INSERT ON input_edge_revisions
WHEN EXISTS (SELECT 1 FROM input_edge_revisions WHERE id = NEW.id
  OR (edge_id = NEW.edge_id AND revision = NEW.revision))
BEGIN SELECT RAISE(ABORT, 'Input edge history is immutable.'); END;
CREATE TRIGGER input_edge_revisions_no_update BEFORE UPDATE ON input_edge_revisions
BEGIN SELECT RAISE(ABORT, 'Input edge history is immutable.'); END;
CREATE TRIGGER input_edge_revisions_no_delete BEFORE DELETE ON input_edge_revisions
BEGIN SELECT RAISE(ABORT, 'Input edge history is immutable.'); END;
''';
