-- Rada sync schema (spec §9). Single-user project.
-- M0: sync_probe · M1: progress_entries + activity_log

create table if not exists sync_probe (
  id uuid primary key default gen_random_uuid(),
  message text not null,
  device_id text not null,
  created_at timestamptz not null default now()
);

create table if not exists progress_entries (
  id text primary key,
  target_type text not null,
  target_id text not null,
  status text not null default 'todo',
  completed_at timestamptz,
  self_score int,
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  device_id text not null default 'unknown',
  deleted boolean not null default false
);

create table if not exists activity_log (
  id text primary key,
  date timestamptz not null,
  minutes int not null,
  kind text not null,
  detail_json text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  device_id text not null default 'unknown',
  deleted boolean not null default false
);

create table if not exists mock_exams (
  id text primary key,
  started_at timestamptz not null,
  sections_json text not null,
  total_pct double precision,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  device_id text not null default 'unknown',
  deleted boolean not null default false
);

create table if not exists answer_keys (
  id text primary key,
  exam_asset_id text not null,
  answers_json text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  device_id text not null default 'unknown',
  deleted boolean not null default false
);

create table if not exists exam_plans (
  id text primary key,
  exam_date timestamptz not null,
  registration_deadline timestamptz not null,
  consultation_date timestamptz,
  registered boolean not null default false,
  location text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  device_id text not null default 'unknown',
  deleted boolean not null default false
);

alter table mock_exams enable row level security;
alter table answer_keys enable row level security;
alter table exam_plans enable row level security;
do $$ begin
  create policy "personal_all" on mock_exams for all using (true) with check (true);
exception when duplicate_object then null; end $$;
do $$ begin
  create policy "personal_all" on answer_keys for all using (true) with check (true);
exception when duplicate_object then null; end $$;
do $$ begin
  create policy "personal_all" on exam_plans for all using (true) with check (true);
exception when duplicate_object then null; end $$;

-- RLS: permissive for now (personal project, anon key kept private).
-- Tighten to authenticated-only when auth is wired.
alter table sync_probe enable row level security;
alter table progress_entries enable row level security;
alter table activity_log enable row level security;

do $$ begin
  create policy "personal_all" on sync_probe for all using (true) with check (true);
exception when duplicate_object then null; end $$;
do $$ begin
  create policy "personal_all" on progress_entries for all using (true) with check (true);
exception when duplicate_object then null; end $$;
do $$ begin
  create policy "personal_all" on activity_log for all using (true) with check (true);
exception when duplicate_object then null; end $$;

-- Vocabulary + writing history (v0.2). Safe to re-run this whole file on an
-- existing project: it only adds what is missing.
create table if not exists vocab_items (
  id text primary key,
  et text not null,
  en text not null,
  example_et text,
  example_en text,
  source text,
  chapter_id text,
  prompt text,
  fsrs_due timestamptz,
  fsrs_last_review timestamptz,
  fsrs_stability double precision not null default 0,
  fsrs_difficulty double precision not null default 0,
  fsrs_state text not null default 'new',
  fsrs_step int,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  device_id text not null default 'unknown',
  deleted boolean not null default false,
  edited_at timestamptz,
  fsrs_updated_at timestamptz
);
-- After v0.10.1: a word's text and its review state are merged separately.
alter table vocab_items add column if not exists edited_at timestamptz;
alter table vocab_items add column if not exists fsrs_updated_at timestamptz;

create table if not exists review_log (
  id text primary key,
  vocab_item_id text not null,
  reviewed_at timestamptz not null,
  rating text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  device_id text not null default 'unknown',
  deleted boolean not null default false
);

create table if not exists practice_sessions (
  id text primary key,
  mode text not null,
  started_at timestamptz not null,
  duration_s int not null default 0,
  llm_backend text,
  payload_json text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  device_id text not null default 'unknown',
  deleted boolean not null default false
);

alter table vocab_items enable row level security;
do $$ begin
  create policy "personal_all" on vocab_items for all using (true) with check (true);
exception when duplicate_object then null; end $$;

alter table review_log enable row level security;
do $$ begin
  create policy "personal_all" on review_log for all using (true) with check (true);
exception when duplicate_object then null; end $$;

alter table practice_sessions enable row level security;
do $$ begin
  create policy "personal_all" on practice_sessions for all using (true) with check (true);
exception when duplicate_object then null; end $$;
