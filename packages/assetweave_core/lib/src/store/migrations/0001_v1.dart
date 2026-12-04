// The leading number matches the schema migration version in ADR-025.
// ignore_for_file: file_names

/// M1 tables only. Starting with the first M1 zip that opens user libraries,
/// leave shipped migrations unchanged and add new numbered migrations.
/// A later baseline must preserve upgrades from every shipped `user_version`.
///
/// Guard each immutable key against conflicting inserts as well. SQLite
/// REPLACE can delete rows without firing DELETE triggers.
const schemaV1 = r'''
CREATE TABLE mutation_clock (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  watermark INTEGER NOT NULL DEFAULT 0 CHECK (watermark >= 0)
) STRICT;
INSERT INTO mutation_clock VALUES (1, 0);

CREATE TABLE authorities (
  id TEXT PRIMARY KEY,
  channel TEXT NOT NULL CHECK (channel IN ('app', 'reported')),
  instruction TEXT NOT NULL CHECK (length(trim(instruction)) > 0),
  recorded_by TEXT NOT NULL CHECK (recorded_by IN ('app', 'agent')),
  recorded_at TEXT NOT NULL
) STRICT;

CREATE TABLE audit_events (
  id INTEGER PRIMARY KEY CHECK (id > 0),
  actor TEXT NOT NULL CHECK (actor IN ('app', 'agent')),
  recorded_at TEXT NOT NULL,
  target_type TEXT NOT NULL,
  target_id TEXT NOT NULL,
  before_json TEXT NOT NULL CHECK (json_valid(before_json)),
  after_json TEXT NOT NULL CHECK (json_valid(after_json)),
  authority_id TEXT REFERENCES authorities(id),
  rationale TEXT
) STRICT;
CREATE INDEX audit_target ON audit_events (target_type, target_id, id DESC);

CREATE TABLE projects (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL CHECK (length(trim(name)) > 0),
  notes TEXT NOT NULL DEFAULT '',
  revision INTEGER NOT NULL DEFAULT 1 CHECK (revision > 0),
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
) STRICT;
CREATE INDEX projects_name ON projects (lower(name), name, id);

CREATE TABLE project_revisions (
  project_id TEXT NOT NULL REFERENCES projects(id),
  revision INTEGER NOT NULL CHECK (revision > 0),
  name TEXT NOT NULL,
  notes TEXT NOT NULL,
  audit_event_id INTEGER NOT NULL UNIQUE
    REFERENCES audit_events(id) DEFERRABLE INITIALLY DEFERRED,
  PRIMARY KEY (project_id, revision)
) STRICT;

-- INSERT guards also cover SQLite's REPLACE conflict action, which can
-- delete rows without running DELETE triggers when recursive triggers are off.
CREATE TRIGGER authorities_no_replace BEFORE INSERT ON authorities
WHEN EXISTS (SELECT 1 FROM authorities WHERE id = NEW.id)
BEGIN SELECT RAISE(ABORT, 'Authority history is immutable.'); END;
CREATE TRIGGER authorities_no_update BEFORE UPDATE ON authorities
BEGIN SELECT RAISE(ABORT, 'Authority history is immutable.'); END;
CREATE TRIGGER authorities_no_delete BEFORE DELETE ON authorities
BEGIN SELECT RAISE(ABORT, 'Authority history is immutable.'); END;

CREATE TRIGGER audit_no_replace BEFORE INSERT ON audit_events
WHEN EXISTS (SELECT 1 FROM audit_events WHERE id = NEW.id)
BEGIN SELECT RAISE(ABORT, 'Audit history is immutable.'); END;
CREATE TRIGGER audit_no_update BEFORE UPDATE ON audit_events
BEGIN SELECT RAISE(ABORT, 'Audit history is immutable.'); END;
CREATE TRIGGER audit_no_delete BEFORE DELETE ON audit_events
BEGIN SELECT RAISE(ABORT, 'Audit history is immutable.'); END;

CREATE TRIGGER projects_no_replace BEFORE INSERT ON projects
WHEN EXISTS (SELECT 1 FROM projects WHERE id = NEW.id)
BEGIN SELECT RAISE(ABORT, 'Projects cannot be replaced.'); END;
CREATE TRIGGER projects_keep_identity BEFORE UPDATE OF id, created_at ON projects
WHEN NEW.id IS NOT OLD.id OR NEW.created_at IS NOT OLD.created_at
BEGIN SELECT RAISE(ABORT, 'Project identity is immutable.'); END;
CREATE TRIGGER projects_no_delete BEFORE DELETE ON projects
BEGIN SELECT RAISE(ABORT, 'Projects cannot be purged.'); END;

CREATE TRIGGER project_revisions_no_replace BEFORE INSERT ON project_revisions
WHEN EXISTS (SELECT 1 FROM project_revisions
             WHERE project_id = NEW.project_id AND revision = NEW.revision)
  OR EXISTS (SELECT 1 FROM project_revisions WHERE audit_event_id = NEW.audit_event_id)
BEGIN SELECT RAISE(ABORT, 'Project history is immutable.'); END;
CREATE TRIGGER project_revisions_no_update BEFORE UPDATE ON project_revisions
BEGIN SELECT RAISE(ABORT, 'Project history is immutable.'); END;
CREATE TRIGGER project_revisions_no_delete BEFORE DELETE ON project_revisions
BEGIN SELECT RAISE(ABORT, 'Project history is immutable.'); END;
''';
