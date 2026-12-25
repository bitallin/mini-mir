ALTER TABLE characters ADD COLUMN body TEXT NOT NULL DEFAULT 'male';
ALTER TABLE characters ADD CONSTRAINT characters_body_check CHECK (body IN ('male', 'female'));
