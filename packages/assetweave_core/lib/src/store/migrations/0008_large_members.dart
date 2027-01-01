// The leading number matches the schema migration version in ADR-025.
// ignore_for_file: file_names

const schemaV8 = r'''
CREATE TABLE new_content_members (
  artifact_id TEXT NOT NULL REFERENCES artifacts(id),
  ordinal INTEGER NOT NULL CHECK (ordinal BETWEEN 0 AND 127),
  source_name TEXT NOT NULL CHECK (length(source_name) > 0),
  byte_count INTEGER NOT NULL CHECK (byte_count BETWEEN 1 AND 134217728),
  sha256 TEXT NOT NULL CHECK (length(sha256) = 64 AND sha256 NOT GLOB '*[^0-9a-f]*'),
  media_type TEXT,
  PRIMARY KEY (artifact_id, ordinal),
  UNIQUE (artifact_id, source_name)
) STRICT;

INSERT INTO new_content_members (artifact_id, ordinal, source_name, byte_count, sha256, media_type)
  SELECT artifact_id, ordinal, source_name, byte_count, sha256, media_type FROM content_members;
DROP TABLE content_members;
ALTER TABLE new_content_members RENAME TO content_members;

CREATE TRIGGER content_members_no_replace BEFORE INSERT ON content_members
WHEN EXISTS (SELECT 1 FROM content_members WHERE artifact_id = NEW.artifact_id
  AND (ordinal = NEW.ordinal OR source_name = NEW.source_name))
BEGIN SELECT RAISE(ABORT, 'Captured members are immutable.'); END;
CREATE TRIGGER content_members_no_update BEFORE UPDATE ON content_members
BEGIN SELECT RAISE(ABORT, 'Captured members are immutable.'); END;
CREATE TRIGGER content_members_no_delete BEFORE DELETE ON content_members
BEGIN SELECT RAISE(ABORT, 'Captured members are immutable.'); END;
''';
