// The leading number matches the schema migration version in ADR-025.
// ignore_for_file: file_names

const schemaV6 = r'''
ALTER TABLE game_projects ADD COLUMN ownership_epoch INTEGER NOT NULL DEFAULT 0
  CHECK (ownership_epoch >= 0);

CREATE TABLE slot_export_targets (
  slot_id TEXT PRIMARY KEY REFERENCES slots(id),
  mode TEXT NOT NULL CHECK (mode IN ('default', 'custom')),
  path TEXT NOT NULL CHECK (length(path) > 0),
  revision INTEGER NOT NULL CHECK (revision > 0),
  updated_at TEXT NOT NULL
) STRICT;

CREATE TABLE export_claims (
  slot_id TEXT NOT NULL REFERENCES slots(id),
  game_project_id TEXT NOT NULL REFERENCES game_projects(id),
  epoch INTEGER NOT NULL CHECK (epoch >= 0),
  path TEXT NOT NULL CHECK (length(path) > 0),
  kind TEXT NOT NULL CHECK (kind IN ('file', 'tree')),
  PRIMARY KEY (slot_id, path, kind)
) STRICT;
CREATE INDEX export_claims_path ON export_claims (path COLLATE NOCASE);
CREATE INDEX export_claims_link ON export_claims (game_project_id, epoch);

CREATE TABLE exports (
  id TEXT PRIMARY KEY,
  slot_id TEXT NOT NULL REFERENCES slots(id),
  game_project_id TEXT NOT NULL REFERENCES game_projects(id),
  epoch INTEGER NOT NULL CHECK (epoch >= 0),
  game_folder TEXT NOT NULL,
  export_root TEXT NOT NULL,
  slot_revision INTEGER NOT NULL CHECK (slot_revision > 0),
  candidate_id TEXT,
  artifact_id TEXT,
  status TEXT NOT NULL CHECK (status IN
    ('writing', 'written', 'up-to-date', 'kept', 'removed', 'failed', 'blocked-modified', 'recovery-cleared')),
  plan_key TEXT NOT NULL,
  intent_id TEXT REFERENCES exports(id),
  planned_json TEXT NOT NULL DEFAULT '[]' CHECK (json_type(planned_json) = 'array'),
  files_json TEXT NOT NULL DEFAULT '[]' CHECK (json_type(files_json) = 'array'),
  retained_json TEXT NOT NULL DEFAULT '[]' CHECK (json_type(retained_json) = 'array'),
  preserved_json TEXT CHECK (preserved_json IS NULL OR json_type(preserved_json) = 'array'),
  detail TEXT,
  selection_audit_event_id INTEGER REFERENCES slot_selections(audit_event_id),
  audit_event_id INTEGER NOT NULL UNIQUE
    REFERENCES audit_events(id) DEFERRABLE INITIALLY DEFERRED,
  recorded_at TEXT NOT NULL,
  FOREIGN KEY (slot_id, slot_revision) REFERENCES slot_revisions(slot_id, revision),
  FOREIGN KEY (candidate_id, slot_id) REFERENCES candidates(id, slot_id),
  FOREIGN KEY (candidate_id, artifact_id) REFERENCES candidates(id, artifact_id)
) STRICT;
CREATE INDEX exports_latest_attempt ON exports (slot_id, epoch, audit_event_id DESC)
  WHERE status <> 'recovery-cleared';
CREATE INDEX exports_latest_baseline ON exports (slot_id, epoch, audit_event_id DESC)
  WHERE status IN ('written', 'kept', 'removed');
CREATE INDEX exports_writing ON exports (slot_id, epoch, audit_event_id DESC)
  WHERE status = 'writing';
CREATE INDEX exports_resolution ON exports (intent_id) WHERE intent_id IS NOT NULL;
CREATE INDEX exports_preserved ON exports (slot_id, epoch, audit_event_id DESC)
  WHERE preserved_json IS NOT NULL;

CREATE TABLE export_member_journal (
  intent_id TEXT NOT NULL REFERENCES exports(id),
  path TEXT NOT NULL,
  staged_identity TEXT NOT NULL,
  observed_identity TEXT NOT NULL,
  observed_sha256 TEXT NOT NULL,
  backup_directory_identity TEXT NOT NULL,
  PRIMARY KEY (intent_id, path)
) STRICT;

CREATE TRIGGER exports_no_replace BEFORE INSERT ON exports
WHEN EXISTS (SELECT 1 FROM exports WHERE id = NEW.id)
  OR EXISTS (SELECT 1 FROM exports WHERE audit_event_id = NEW.audit_event_id)
BEGIN SELECT RAISE(ABORT, 'Export history is immutable.'); END;
CREATE TRIGGER exports_no_update BEFORE UPDATE ON exports
BEGIN SELECT RAISE(ABORT, 'Export history is immutable.'); END;
CREATE TRIGGER exports_no_delete BEFORE DELETE ON exports
BEGIN SELECT RAISE(ABORT, 'Export history is immutable.'); END;

CREATE TRIGGER export_member_journal_no_replace BEFORE INSERT ON export_member_journal
WHEN EXISTS (SELECT 1 FROM export_member_journal WHERE intent_id = NEW.intent_id AND path = NEW.path)
BEGIN SELECT RAISE(ABORT, 'Export checkpoints are immutable.'); END;
CREATE TRIGGER export_member_journal_no_update BEFORE UPDATE ON export_member_journal
BEGIN SELECT RAISE(ABORT, 'Export checkpoints are immutable.'); END;
CREATE TRIGGER export_member_journal_no_delete BEFORE DELETE ON export_member_journal
BEGIN SELECT RAISE(ABORT, 'Export checkpoints are immutable.'); END;
''';
