--
-- PostgreSQL database dump
--

\restrict Tf00puclTTWT5A6HwgSHtlU0jfSzsbB0g6kkChNV8JgGlmIQ9d5deUiesxCNj4R

-- Dumped from database version 16.16 (Debian 16.16-1.pgdg13+1)
-- Dumped by pg_dump version 16.16 (Debian 16.16-1.pgdg13+1)

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: account_sessions; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.account_sessions (
    token_hash bytea NOT NULL,
    account_id uuid NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE public.account_sessions OWNER TO postgres;

--
-- Name: accounts; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.accounts (
    account_id uuid NOT NULL,
    username text NOT NULL,
    password_hash bytea NOT NULL,
    password_salt bytea NOT NULL,
    password_iterations integer NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT accounts_password_iterations_check CHECK ((password_iterations > 0))
);


ALTER TABLE public.accounts OWNER TO postgres;

--
-- Name: characters; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.characters (
    realm_id text NOT NULL,
    character_id text NOT NULL,
    resume_token_hash bytea,
    map_id text NOT NULL,
    position_x double precision NOT NULL,
    position_z double precision NOT NULL,
    revision bigint DEFAULT 0 NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    combat_state jsonb,
    progress_state jsonb,
    account_id uuid,
    name text,
    name_key text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    quest_state jsonb,
    CONSTRAINT characters_revision_check CHECK ((revision >= 0))
);


ALTER TABLE public.characters OWNER TO postgres;

--
-- Name: pickup_claims; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.pickup_claims (
    realm_id text NOT NULL,
    map_id text NOT NULL,
    character_id text NOT NULL,
    request_id text NOT NULL,
    drop_id text NOT NULL,
    item_id text NOT NULL,
    committed_revision bigint NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    instance_slot integer DEFAULT 0 NOT NULL,
    CONSTRAINT pickup_claims_committed_revision_check CHECK ((committed_revision > 0)),
    CONSTRAINT pickup_claims_instance_slot_check CHECK ((instance_slot >= 0))
);


ALTER TABLE public.pickup_claims OWNER TO postgres;

--
-- Name: position_checkpoints; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.position_checkpoints (
    realm_id text NOT NULL,
    character_id text NOT NULL,
    operation_id text NOT NULL,
    expected_revision bigint NOT NULL,
    position_x double precision NOT NULL,
    position_z double precision NOT NULL,
    committed_revision bigint NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    combat_state jsonb,
    progress_state jsonb,
    quest_state jsonb,
    map_id text,
    CONSTRAINT position_checkpoints_operation_id_check CHECK ((length(operation_id) > 0))
);


ALTER TABLE public.position_checkpoints OWNER TO postgres;

--
-- Name: schema_migrations; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.schema_migrations (
    version integer NOT NULL,
    applied_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE public.schema_migrations OWNER TO postgres;

--
-- Name: settlement_audit; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.settlement_audit (
    realm_id text NOT NULL,
    settlement_id text NOT NULL,
    map_id text NOT NULL,
    instance_slot integer NOT NULL,
    kind text NOT NULL,
    subject_id text NOT NULL,
    target_id text DEFAULT ''::text NOT NULL,
    winner_id text DEFAULT ''::text NOT NULL,
    loser_id text DEFAULT ''::text NOT NULL,
    drop_id text DEFAULT ''::text NOT NULL,
    item_id text DEFAULT ''::text NOT NULL,
    detail jsonb,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT settlement_audit_instance_slot_check CHECK ((instance_slot >= 0)),
    CONSTRAINT settlement_audit_kind_check CHECK (((length(kind) > 0) AND (length(kind) <= 40)))
);


ALTER TABLE public.settlement_audit OWNER TO postgres;

--
-- Name: world_combat_state; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.world_combat_state (
    realm_id text NOT NULL,
    map_id text NOT NULL,
    state jsonb NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    instance_slot integer DEFAULT 0 NOT NULL,
    CONSTRAINT world_combat_state_instance_slot_check CHECK ((instance_slot >= 0))
);


ALTER TABLE public.world_combat_state OWNER TO postgres;

--
-- Name: world_drop_state; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.world_drop_state (
    realm_id text NOT NULL,
    map_id text NOT NULL,
    state jsonb NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    instance_slot integer DEFAULT 0 NOT NULL,
    CONSTRAINT world_drop_state_instance_slot_check CHECK ((instance_slot >= 0))
);


ALTER TABLE public.world_drop_state OWNER TO postgres;

--
-- Name: world_ownership; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.world_ownership (
    realm_id text NOT NULL,
    map_id text NOT NULL,
    epoch bigint NOT NULL,
    instance_slot integer DEFAULT 0 NOT NULL,
    CONSTRAINT world_ownership_epoch_check CHECK ((epoch > 0)),
    CONSTRAINT world_ownership_instance_slot_check CHECK ((instance_slot >= 0))
);


ALTER TABLE public.world_ownership OWNER TO postgres;

--
-- Name: world_tickets; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.world_tickets (
    ticket_hash bytea NOT NULL,
    realm_id text NOT NULL,
    map_id text NOT NULL,
    instance_slot integer NOT NULL,
    account_id uuid NOT NULL,
    character_id text NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT world_tickets_instance_slot_check CHECK ((instance_slot >= 0))
);


ALTER TABLE public.world_tickets OWNER TO postgres;

--
-- Data for Name: account_sessions; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.account_sessions (token_hash, account_id, expires_at, created_at) FROM stdin;
\.


--
-- Data for Name: accounts; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.accounts (account_id, username, password_hash, password_salt, password_iterations, created_at, updated_at) FROM stdin;
11111111-1111-4111-8111-111111111111	legacy_keeper	\\x5eb6412fd6ec05387c2006cd1807dd6d2a1f438294be0e098b21e8ac1911074e	\\x00112233445566778899aabbccddeeff	1000	2026-12-21 11:45:53.682824+00	2026-12-21 11:45:53.682824+00
\.


--
-- Data for Name: characters; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.characters (realm_id, character_id, resume_token_hash, map_id, position_x, position_z, revision, updated_at, combat_state, progress_state, account_id, name, name_key, created_at, quest_state) FROM stdin;
realm.legacy	legacy-char-001	\\x762ae1a4a61fa1f7f93d46b7c7bb549360cbb3c9c46f121038dd08280f350019	map.nightfall_ashroad	0	0	5	2026-12-21 11:45:53.682824+00	\N	{"xp": 10, "level": 3}	11111111-1111-4111-8111-111111111111	旧夜行者	旧夜行者	2026-12-21 11:45:53.682824+00	\N
\.


--
-- Data for Name: pickup_claims; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.pickup_claims (realm_id, map_id, character_id, request_id, drop_id, item_id, committed_revision, created_at, instance_slot) FROM stdin;
\.


--
-- Data for Name: position_checkpoints; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.position_checkpoints (realm_id, character_id, operation_id, expected_revision, position_x, position_z, committed_revision, created_at, combat_state, progress_state, quest_state, map_id) FROM stdin;
realm.legacy	legacy-char-001	legacy-op-1	4	0	0	5	2026-12-21 11:45:53.682824+00	\N	{"level": 3}	\N	map.nightfall_ashroad
\.


--
-- Data for Name: schema_migrations; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.schema_migrations (version, applied_at) FROM stdin;
1	2026-12-21 11:45:51.400844+00
2	2026-12-21 11:45:51.734061+00
3	2026-12-21 11:45:52.101195+00
4	2026-12-21 11:45:52.464632+00
5	2026-12-21 11:45:52.795127+00
6	2026-12-21 11:45:53.168601+00
7	2026-12-21 11:45:53.520741+00
\.


--
-- Data for Name: settlement_audit; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.settlement_audit (realm_id, settlement_id, map_id, instance_slot, kind, subject_id, target_id, winner_id, loser_id, drop_id, item_id, detail, created_at) FROM stdin;
realm.legacy	legacy-settle-1	map.nightfall_ashroad	0	portal_transfer	legacy-char-001	map.crown_sanctum					{"portal": "portal.legacy"}	2026-12-21 11:45:53.682824+00
\.


--
-- Data for Name: world_combat_state; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.world_combat_state (realm_id, map_id, state, updated_at, instance_slot) FROM stdin;
\.


--
-- Data for Name: world_drop_state; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.world_drop_state (realm_id, map_id, state, updated_at, instance_slot) FROM stdin;
\.


--
-- Data for Name: world_ownership; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.world_ownership (realm_id, map_id, epoch, instance_slot) FROM stdin;
realm.legacy	map.nightfall_ashroad	7	0
\.


--
-- Data for Name: world_tickets; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.world_tickets (ticket_hash, realm_id, map_id, instance_slot, account_id, character_id, expires_at, created_at) FROM stdin;
\.


--
-- Name: account_sessions account_sessions_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.account_sessions
    ADD CONSTRAINT account_sessions_pkey PRIMARY KEY (token_hash);


--
-- Name: accounts accounts_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.accounts
    ADD CONSTRAINT accounts_pkey PRIMARY KEY (account_id);


--
-- Name: characters characters_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.characters
    ADD CONSTRAINT characters_pkey PRIMARY KEY (realm_id, character_id);


--
-- Name: characters characters_resume_token_hash_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.characters
    ADD CONSTRAINT characters_resume_token_hash_key UNIQUE (resume_token_hash);


--
-- Name: pickup_claims pickup_claims_drop_slot; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.pickup_claims
    ADD CONSTRAINT pickup_claims_drop_slot UNIQUE (realm_id, instance_slot, map_id, drop_id);


--
-- Name: pickup_claims pickup_claims_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.pickup_claims
    ADD CONSTRAINT pickup_claims_pkey PRIMARY KEY (realm_id, instance_slot, character_id, request_id);


--
-- Name: position_checkpoints position_checkpoints_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.position_checkpoints
    ADD CONSTRAINT position_checkpoints_pkey PRIMARY KEY (realm_id, character_id, operation_id);


--
-- Name: schema_migrations schema_migrations_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.schema_migrations
    ADD CONSTRAINT schema_migrations_pkey PRIMARY KEY (version);


--
-- Name: settlement_audit settlement_audit_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.settlement_audit
    ADD CONSTRAINT settlement_audit_pkey PRIMARY KEY (realm_id, settlement_id);


--
-- Name: world_combat_state world_combat_state_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.world_combat_state
    ADD CONSTRAINT world_combat_state_pkey PRIMARY KEY (realm_id, map_id, instance_slot);


--
-- Name: world_drop_state world_drop_state_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.world_drop_state
    ADD CONSTRAINT world_drop_state_pkey PRIMARY KEY (realm_id, map_id, instance_slot);


--
-- Name: world_ownership world_ownership_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.world_ownership
    ADD CONSTRAINT world_ownership_pkey PRIMARY KEY (realm_id, map_id, instance_slot);


--
-- Name: world_tickets world_tickets_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.world_tickets
    ADD CONSTRAINT world_tickets_pkey PRIMARY KEY (ticket_hash);


--
-- Name: account_sessions_account; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX account_sessions_account ON public.account_sessions USING btree (account_id);


--
-- Name: accounts_username_unique; Type: INDEX; Schema: public; Owner: postgres
--

CREATE UNIQUE INDEX accounts_username_unique ON public.accounts USING btree (lower(username));


--
-- Name: characters_account; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX characters_account ON public.characters USING btree (account_id, realm_id);


--
-- Name: characters_realm_name; Type: INDEX; Schema: public; Owner: postgres
--

CREATE UNIQUE INDEX characters_realm_name ON public.characters USING btree (realm_id, name_key) WHERE (name_key IS NOT NULL);


--
-- Name: settlement_audit_map; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX settlement_audit_map ON public.settlement_audit USING btree (realm_id, map_id, instance_slot, created_at);


--
-- Name: world_tickets_character; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX world_tickets_character ON public.world_tickets USING btree (realm_id, character_id);


--
-- Name: world_tickets_expiry; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX world_tickets_expiry ON public.world_tickets USING btree (expires_at);


--
-- Name: account_sessions account_sessions_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.account_sessions
    ADD CONSTRAINT account_sessions_account_id_fkey FOREIGN KEY (account_id) REFERENCES public.accounts(account_id) ON DELETE CASCADE;


--
-- Name: characters characters_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.characters
    ADD CONSTRAINT characters_account_id_fkey FOREIGN KEY (account_id) REFERENCES public.accounts(account_id) ON DELETE CASCADE;


--
-- Name: pickup_claims pickup_claims_realm_id_character_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.pickup_claims
    ADD CONSTRAINT pickup_claims_realm_id_character_id_fkey FOREIGN KEY (realm_id, character_id) REFERENCES public.characters(realm_id, character_id) ON DELETE CASCADE;


--
-- Name: position_checkpoints position_checkpoints_realm_id_character_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.position_checkpoints
    ADD CONSTRAINT position_checkpoints_realm_id_character_id_fkey FOREIGN KEY (realm_id, character_id) REFERENCES public.characters(realm_id, character_id) ON DELETE CASCADE;


--
-- Name: world_tickets world_tickets_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.world_tickets
    ADD CONSTRAINT world_tickets_account_id_fkey FOREIGN KEY (account_id) REFERENCES public.accounts(account_id) ON DELETE CASCADE;


--
-- Name: world_tickets world_tickets_realm_id_character_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.world_tickets
    ADD CONSTRAINT world_tickets_realm_id_character_id_fkey FOREIGN KEY (realm_id, character_id) REFERENCES public.characters(realm_id, character_id) ON DELETE CASCADE;


--
-- PostgreSQL database dump complete
--

\unrestrict Tf00puclTTWT5A6HwgSHtlU0jfSzsbB0g6kkChNV8JgGlmIQ9d5deUiesxCNj4R

