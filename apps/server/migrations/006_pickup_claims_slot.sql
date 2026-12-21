-- Pickup claims must be scoped to the map instance slot: each slot allocates
-- its own drop sequence ("drop.1", "drop.2", ...) and must not collide with
-- another slot's claim for a same-numbered drop.
ALTER TABLE pickup_claims ADD COLUMN instance_slot INTEGER NOT NULL DEFAULT 0 CHECK (instance_slot >= 0);
ALTER TABLE pickup_claims DROP CONSTRAINT pickup_claims_pkey;
ALTER TABLE pickup_claims DROP CONSTRAINT pickup_claims_realm_id_map_id_drop_id_key;
ALTER TABLE pickup_claims ADD PRIMARY KEY (realm_id, instance_slot, character_id, request_id);
ALTER TABLE pickup_claims ADD CONSTRAINT pickup_claims_drop_slot UNIQUE (realm_id, instance_slot, map_id, drop_id);
