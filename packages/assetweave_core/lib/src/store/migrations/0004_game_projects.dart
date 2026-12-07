// The leading number matches the schema migration version in ADR-025.
// ignore_for_file: file_names

const schemaV4 = r'''
CREATE TABLE game_projects (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL UNIQUE REFERENCES projects(id),
  root_path TEXT NOT NULL,
  engine TEXT NOT NULL CHECK (engine IN ('godot', 'generic')),
  engine_name TEXT NOT NULL,
  export_root TEXT NOT NULL DEFAULT 'art',
  on_clear TEXT NOT NULL DEFAULT 'keep' CHECK (on_clear IN ('keep', 'remove-unmodified')),
  revision INTEGER NOT NULL DEFAULT 1 CHECK (revision > 0),
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
) STRICT;

CREATE TABLE game_project_agent_targets (
  game_project_id TEXT NOT NULL REFERENCES game_projects(id),
  client TEXT NOT NULL CHECK (client IN ('claudeCode', 'omp', 'codex', 'antigravity')),
  user_config_path TEXT CHECK (user_config_path IS NULL OR length(user_config_path) > 0),
  PRIMARY KEY (game_project_id, client)
) STRICT;

CREATE TRIGGER game_projects_identity BEFORE UPDATE OF id, project_id ON game_projects
WHEN NEW.id IS NOT OLD.id OR NEW.project_id IS NOT OLD.project_id
BEGIN SELECT RAISE(ABORT, 'Game project identity cannot change.'); END;

CREATE TRIGGER game_project_agent_targets_identity
BEFORE UPDATE OF game_project_id, client ON game_project_agent_targets
WHEN NEW.game_project_id IS NOT OLD.game_project_id OR NEW.client IS NOT OLD.client
BEGIN SELECT RAISE(ABORT, 'Agent target identity cannot change.'); END;
''';
