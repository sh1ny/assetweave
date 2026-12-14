// The leading number matches the schema migration version in ADR-025.
// ignore_for_file: file_names

const schemaV7 = r'''
CREATE TABLE game_size_settings (
  game_project_id TEXT PRIMARY KEY REFERENCES game_projects(id),
  tile_size INTEGER NOT NULL CHECK (tile_size BETWEEN 8 AND 256),
  reference_slot_id TEXT,
  reference_label TEXT,
  revision INTEGER NOT NULL CHECK (revision > 0),
  CHECK ((reference_slot_id IS NULL) = (reference_label IS NULL))
) STRICT;

CREATE TABLE slot_footprints (
  slot_id TEXT PRIMARY KEY REFERENCES slots(id),
  width INTEGER NOT NULL CHECK (width BETWEEN 1 AND 64),
  height INTEGER NOT NULL CHECK (height BETWEEN 1 AND 64),
  revision INTEGER NOT NULL CHECK (revision > 0)
) STRICT;
''';
