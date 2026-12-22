--
-- PostgreSQL database dump
--

\restrict eRvHqIRddgJvhpeYbDIiqq4IdRrKzDmYwnqLwRtigXT6c2gvILWX3eTVVgRunq3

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
-- Name: announcements; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.announcements (
    realm_id text NOT NULL,
    announcement_id uuid NOT NULL,
    text text NOT NULL,
    kind text DEFAULT 'normal'::text NOT NULL,
    status text NOT NULL,
    created_by uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    revoked_at timestamp with time zone,
    revoked_by uuid,
    CONSTRAINT announcements_kind_check CHECK ((kind = ANY (ARRAY['normal'::text, 'urgent'::text]))),
    CONSTRAINT announcements_status_check CHECK ((status = ANY (ARRAY['active'::text, 'revoked'::text]))),
    CONSTRAINT announcements_text_check CHECK (((length(text) >= 1) AND (length(text) <= 80)))
);


ALTER TABLE public.announcements OWNER TO postgres;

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
-- Name: ops_accounts; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.ops_accounts (
    operator_id uuid NOT NULL,
    username text NOT NULL,
    username_key text NOT NULL,
    password_hash bytea NOT NULL,
    password_salt bytea NOT NULL,
    password_iterations integer NOT NULL,
    role text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ops_accounts_password_iterations_check CHECK ((password_iterations > 0)),
    CONSTRAINT ops_accounts_role_check CHECK ((role = ANY (ARRAY['viewer'::text, 'operator'::text, 'admin'::text])))
);


ALTER TABLE public.ops_accounts OWNER TO postgres;

--
-- Name: ops_audit; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.ops_audit (
    audit_id bigint NOT NULL,
    realm_id text NOT NULL,
    operator_id uuid NOT NULL,
    operator_username text NOT NULL,
    action text NOT NULL,
    target_id text DEFAULT ''::text NOT NULL,
    request_id text DEFAULT ''::text NOT NULL,
    detail jsonb,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ops_audit_action_check CHECK (((length(action) >= 1) AND (length(action) <= 40)))
);


ALTER TABLE public.ops_audit OWNER TO postgres;

--
-- Name: ops_audit_audit_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.ops_audit_audit_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.ops_audit_audit_id_seq OWNER TO postgres;

--
-- Name: ops_audit_audit_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.ops_audit_audit_id_seq OWNED BY public.ops_audit.audit_id;


--
-- Name: ops_realm_grants; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.ops_realm_grants (
    operator_id uuid NOT NULL,
    realm_id text NOT NULL
);


ALTER TABLE public.ops_realm_grants OWNER TO postgres;

--
-- Name: ops_requests; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.ops_requests (
    operator_id uuid NOT NULL,
    request_id text NOT NULL,
    realm_id text NOT NULL,
    action text NOT NULL,
    payload_hash text NOT NULL,
    result jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ops_requests_action_check CHECK (((length(action) >= 1) AND (length(action) <= 40))),
    CONSTRAINT ops_requests_payload_hash_check CHECK ((length(payload_hash) = 64)),
    CONSTRAINT ops_requests_request_id_check CHECK (((length(request_id) >= 8) AND (length(request_id) <= 64)))
);


ALTER TABLE public.ops_requests OWNER TO postgres;

--
-- Name: ops_sessions; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.ops_sessions (
    token_hash bytea NOT NULL,
    operator_id uuid NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE public.ops_sessions OWNER TO postgres;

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
-- Name: realm_events; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.realm_events (
    realm_id text NOT NULL,
    event_id text NOT NULL,
    status text NOT NULL,
    starts_at timestamp with time zone NOT NULL,
    ends_at timestamp with time zone NOT NULL,
    updated_by uuid NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    CONSTRAINT realm_events_check CHECK ((ends_at > starts_at)),
    CONSTRAINT realm_events_event_id_check CHECK (((length(event_id) >= 1) AND (length(event_id) <= 64))),
    CONSTRAINT realm_events_revision_check CHECK ((revision > 0)),
    CONSTRAINT realm_events_status_check CHECK ((status = ANY (ARRAY['active'::text, 'stopped'::text])))
);


ALTER TABLE public.realm_events OWNER TO postgres;

--
-- Name: realms; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.realms (
    realm_id text NOT NULL,
    display_name text NOT NULL,
    status text NOT NULL,
    api_base text NOT NULL,
    map_id text NOT NULL,
    content_version text NOT NULL,
    map_instances integer NOT NULL,
    max_players_per_map integer NOT NULL,
    players_online integer DEFAULT 0 NOT NULL,
    heartbeat_at timestamp with time zone DEFAULT now() NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT realms_api_base_check CHECK (((length(api_base) >= 1) AND (length(api_base) <= 256))),
    CONSTRAINT realms_content_version_check CHECK ((length(content_version) = 64)),
    CONSTRAINT realms_display_name_check CHECK (((length(display_name) >= 1) AND (length(display_name) <= 64))),
    CONSTRAINT realms_map_id_check CHECK (((length(map_id) >= 1) AND (length(map_id) <= 64))),
    CONSTRAINT realms_map_instances_check CHECK (((map_instances >= 1) AND (map_instances <= 8))),
    CONSTRAINT realms_max_players_per_map_check CHECK ((max_players_per_map > 0)),
    CONSTRAINT realms_players_online_check CHECK ((players_online >= 0)),
    CONSTRAINT realms_realm_id_check CHECK (((length(realm_id) >= 1) AND (length(realm_id) <= 64))),
    CONSTRAINT realms_status_check CHECK ((status = ANY (ARRAY['open'::text, 'maintenance'::text])))
);


ALTER TABLE public.realms OWNER TO postgres;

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
-- Name: ops_audit audit_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ops_audit ALTER COLUMN audit_id SET DEFAULT nextval('public.ops_audit_audit_id_seq'::regclass);


--
-- Data for Name: account_sessions; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.account_sessions (token_hash, account_id, expires_at, created_at) FROM stdin;
\\x68b6154c1028cd0693f662e5ddca08ecab07024c645b980c049e338b2a46e614	11111111-1111-4111-8111-111111111111	2027-01-20 11:45:56.971449+00	2026-12-21 11:45:56.971837+00
\.


--
-- Data for Name: accounts; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.accounts (account_id, username, password_hash, password_salt, password_iterations, created_at, updated_at) FROM stdin;
11111111-1111-4111-8111-111111111111	legacy_keeper	\\x5eb6412fd6ec05387c2006cd1807dd6d2a1f438294be0e098b21e8ac1911074e	\\x00112233445566778899aabbccddeeff	1000	2026-12-21 11:45:53.682824+00	2026-12-21 11:45:53.682824+00
\.


--
-- Data for Name: announcements; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.announcements (realm_id, announcement_id, text, kind, status, created_by, created_at, expires_at, revoked_at, revoked_by) FROM stdin;
realm.legacy	5ca93edb-060e-4a31-a822-5cb95f050c88	旧区升级成功公告	normal	active	656c4e9a-235e-4cc8-b17f-2996e634f6db	2026-12-21 11:45:57.195214+00	2026-12-21 11:55:57.195214+00	\N	\N
\.


--
-- Data for Name: characters; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.characters (realm_id, character_id, resume_token_hash, map_id, position_x, position_z, revision, updated_at, combat_state, progress_state, account_id, name, name_key, created_at, quest_state) FROM stdin;
realm.legacy	legacy-char-001	\\x762ae1a4a61fa1f7f93d46b7c7bb549360cbb3c9c46f121038dd08280f350019	map.nightfall_ashroad	0	0	5	2026-12-21 11:45:53.682824+00	\N	{"xp": 10, "level": 3}	11111111-1111-4111-8111-111111111111	旧夜行者	旧夜行者	2026-12-21 11:45:53.682824+00	\N
\.


--
-- Data for Name: ops_accounts; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.ops_accounts (operator_id, username, username_key, password_hash, password_salt, password_iterations, role, created_at) FROM stdin;
656c4e9a-235e-4cc8-b17f-2996e634f6db	legacy_ops	legacy_ops	\\x59ab9fb791d7ae5d6b0cf6ce4a7e139c42851fcd83903d478f729f457c9e8e5b	\\x769ad42c9532de08989d1a3711d1f369	210000	operator	2026-12-21 11:45:57.085673+00
\.


--
-- Data for Name: ops_audit; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.ops_audit (audit_id, realm_id, operator_id, operator_username, action, target_id, request_id, detail, created_at) FROM stdin;
1	realm.legacy	656c4e9a-235e-4cc8-b17f-2996e634f6db	legacy_ops	announcement.publish	5ca93edb-060e-4a31-a822-5cb95f050c88	release-ann-1	{"kind": "normal", "text": "旧区升级成功公告", "expires_at": "2026-12-21T11:55:57.195214428Z"}	2026-12-21 11:45:57.193115+00
2	realm.legacy	656c4e9a-235e-4cc8-b17f-2996e634f6db	legacy_ops	event.start	event.ash_tide	release-evt-1	{"ends_at": "2026-12-21T11:48:57.200562408Z", "starts_at": "2026-12-21T11:45:57.200562408Z", "duration_s": 180, "display_name": "灰烬潮汐"}	2026-12-21 11:45:57.199879+00
\.


--
-- Data for Name: ops_realm_grants; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.ops_realm_grants (operator_id, realm_id) FROM stdin;
656c4e9a-235e-4cc8-b17f-2996e634f6db	realm.legacy
\.


--
-- Data for Name: ops_requests; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.ops_requests (operator_id, request_id, realm_id, action, payload_hash, result, created_at) FROM stdin;
656c4e9a-235e-4cc8-b17f-2996e634f6db	release-ann-1	realm.legacy	announcement.publish	c3c5a3a3a2c4e7640f7bbf18014b5cd007a4ccbff13a69272b74dc05ae2fa6ef	{"replayed": false, "announcement": {"id": "5ca93edb-060e-4a31-a822-5cb95f050c88", "kind": "normal", "text": "旧区升级成功公告", "status": "active", "realm_id": "realm.legacy", "created_at": "2026-12-21T11:45:57.195214428Z", "expires_at": "2026-12-21T11:55:57.195214428Z"}}	2026-12-21 11:45:57.193115+00
656c4e9a-235e-4cc8-b17f-2996e634f6db	release-evt-1	realm.legacy	event.start	c08ce9515dbbdfd3ed4ab0aac92650615100bfea91191caf7339ac530f883990	{"event": {"id": "event.ash_tide", "status": "active", "ends_at": "2026-12-21T11:48:57.200562408Z", "realm_id": "realm.legacy", "revision": 1, "starts_at": "2026-12-21T11:45:57.200562408Z", "duration_s": 180, "display_name": "灰烬潮汐"}, "replayed": false}	2026-12-21 11:45:57.199879+00
\.


--
-- Data for Name: ops_sessions; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.ops_sessions (token_hash, operator_id, expires_at, created_at) FROM stdin;
\\xc6c1e49bac3c0bd3a14a103a0bdd2e5a9894f721b4af69450a95418b3186b4d4	656c4e9a-235e-4cc8-b17f-2996e634f6db	2026-12-21 23:45:57.188923+00	2026-12-21 11:45:57.189415+00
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
-- Data for Name: realm_events; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.realm_events (realm_id, event_id, status, starts_at, ends_at, updated_by, updated_at, revision) FROM stdin;
realm.legacy	event.ash_tide	active	2026-12-21 11:45:57.200562+00	2026-12-21 11:48:57.200562+00	656c4e9a-235e-4cc8-b17f-2996e634f6db	2026-12-21 11:45:57.200562+00	1
\.


--
-- Data for Name: realms; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.realms (realm_id, display_name, status, api_base, map_id, content_version, map_instances, max_players_per_map, players_online, heartbeat_at, created_at, updated_at) FROM stdin;
realm.legacy	旧世边城	open	http://127.0.0.1:54878	map.nightfall_ashroad	6faec30e6e93247e938cd4e050d83183e21e197942606122b70d8b1b6e0b9c5c	1	24	0	2026-12-21 11:45:58.261119+00	2026-12-21 11:45:55.296847+00	2026-12-21 11:45:55.296847+00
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
8	2026-12-21 11:45:55.208034+00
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
realm.legacy	map.nightfall_ashroad	9	0
realm.legacy	map.crown_sanctum	2	0
\.


--
-- Data for Name: world_tickets; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.world_tickets (ticket_hash, realm_id, map_id, instance_slot, account_id, character_id, expires_at, created_at) FROM stdin;
\.


--
-- Name: ops_audit_audit_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.ops_audit_audit_id_seq', 2, true);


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
-- Name: announcements announcements_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.announcements
    ADD CONSTRAINT announcements_pkey PRIMARY KEY (announcement_id);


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
-- Name: ops_accounts ops_accounts_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ops_accounts
    ADD CONSTRAINT ops_accounts_pkey PRIMARY KEY (operator_id);


--
-- Name: ops_accounts ops_accounts_username_key_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ops_accounts
    ADD CONSTRAINT ops_accounts_username_key_key UNIQUE (username_key);


--
-- Name: ops_audit ops_audit_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ops_audit
    ADD CONSTRAINT ops_audit_pkey PRIMARY KEY (audit_id);


--
-- Name: ops_realm_grants ops_realm_grants_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ops_realm_grants
    ADD CONSTRAINT ops_realm_grants_pkey PRIMARY KEY (operator_id, realm_id);


--
-- Name: ops_requests ops_requests_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ops_requests
    ADD CONSTRAINT ops_requests_pkey PRIMARY KEY (operator_id, request_id);


--
-- Name: ops_sessions ops_sessions_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ops_sessions
    ADD CONSTRAINT ops_sessions_pkey PRIMARY KEY (token_hash);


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
-- Name: realm_events realm_events_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.realm_events
    ADD CONSTRAINT realm_events_pkey PRIMARY KEY (realm_id, event_id);


--
-- Name: realms realms_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.realms
    ADD CONSTRAINT realms_pkey PRIMARY KEY (realm_id);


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
-- Name: announcements_active; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX announcements_active ON public.announcements USING btree (realm_id, status, expires_at, created_at DESC);


--
-- Name: characters_account; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX characters_account ON public.characters USING btree (account_id, realm_id);


--
-- Name: characters_realm_name; Type: INDEX; Schema: public; Owner: postgres
--

CREATE UNIQUE INDEX characters_realm_name ON public.characters USING btree (realm_id, name_key) WHERE (name_key IS NOT NULL);


--
-- Name: ops_audit_realm; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX ops_audit_realm ON public.ops_audit USING btree (realm_id, created_at DESC, audit_id DESC);


--
-- Name: ops_sessions_expiry; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX ops_sessions_expiry ON public.ops_sessions USING btree (expires_at);


--
-- Name: ops_sessions_operator; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX ops_sessions_operator ON public.ops_sessions USING btree (operator_id);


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
-- Name: announcements announcements_created_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.announcements
    ADD CONSTRAINT announcements_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.ops_accounts(operator_id);


--
-- Name: announcements announcements_realm_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.announcements
    ADD CONSTRAINT announcements_realm_id_fkey FOREIGN KEY (realm_id) REFERENCES public.realms(realm_id) ON DELETE CASCADE;


--
-- Name: characters characters_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.characters
    ADD CONSTRAINT characters_account_id_fkey FOREIGN KEY (account_id) REFERENCES public.accounts(account_id) ON DELETE CASCADE;


--
-- Name: ops_realm_grants ops_realm_grants_operator_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ops_realm_grants
    ADD CONSTRAINT ops_realm_grants_operator_id_fkey FOREIGN KEY (operator_id) REFERENCES public.ops_accounts(operator_id) ON DELETE CASCADE;


--
-- Name: ops_realm_grants ops_realm_grants_realm_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ops_realm_grants
    ADD CONSTRAINT ops_realm_grants_realm_id_fkey FOREIGN KEY (realm_id) REFERENCES public.realms(realm_id) ON DELETE CASCADE;


--
-- Name: ops_requests ops_requests_operator_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ops_requests
    ADD CONSTRAINT ops_requests_operator_id_fkey FOREIGN KEY (operator_id) REFERENCES public.ops_accounts(operator_id) ON DELETE CASCADE;


--
-- Name: ops_sessions ops_sessions_operator_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ops_sessions
    ADD CONSTRAINT ops_sessions_operator_id_fkey FOREIGN KEY (operator_id) REFERENCES public.ops_accounts(operator_id) ON DELETE CASCADE;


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
-- Name: realm_events realm_events_realm_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.realm_events
    ADD CONSTRAINT realm_events_realm_id_fkey FOREIGN KEY (realm_id) REFERENCES public.realms(realm_id) ON DELETE CASCADE;


--
-- Name: realm_events realm_events_updated_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.realm_events
    ADD CONSTRAINT realm_events_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.ops_accounts(operator_id);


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

\unrestrict eRvHqIRddgJvhpeYbDIiqq4IdRrKzDmYwnqLwRtigXT6c2gvILWX3eTVVgRunq3

