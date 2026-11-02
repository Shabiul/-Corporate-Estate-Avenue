-- Run in the Supabase SQL editor.
create table if not exists inquiries (
  id bigint generated always as identity primary key,
  name text not null,
  email text not null,
  phone text,
  service text,
  message text,
  created_at timestamptz not null default now()
);

create table if not exists properties (
  id bigint generated always as identity primary key,
  name text not null,
  phone text not null,
  email text not null,
  property_type text not null,
  property_name text not null,
  property_location text not null,
  property_bhk text not null,
  property_price text not null,
  property_description text default '',
  images jsonb not null default '[]',
  listing_type text not null default 'Sale',
  cover_thumb text,
  status text not null default 'pending',
  approved_at timestamptz,
  created_at timestamptz not null default now()
);

-- The server uses the service-role key, which bypasses RLS. Enabling RLS with no
-- policies blocks everything else (e.g. the public anon key).
alter table inquiries enable row level security;
alter table properties enable row level security;

-- Storage: create a PUBLIC bucket named "property-images".

-- Approval workflow: owner submissions start as 'pending' and only appear on the
-- public site once an admin approves them. (Safe to re-run; upgrades existing tables.)
alter table properties add column if not exists listing_type text not null default 'Sale';
alter table properties add column if not exists status text not null default 'pending';
alter table properties add column if not exists approved_at timestamptz;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'properties_status_check') then
    alter table properties add constraint properties_status_check check (status in ('pending', 'approved', 'rejected'));
  end if;
end $$;
create index if not exists properties_status_idx on properties (status, approved_at desc);

-- Performance: small cover image for listing cards, and indexes for the admin lists
alter table properties add column if not exists cover_thumb text;
create index if not exists properties_created_idx on properties (created_at desc);
create index if not exists inquiries_created_idx on inquiries (created_at desc);

-- CRM: enquiry pipeline, follow-ups, notes and lead source; featured listings and admin notes
alter table inquiries add column if not exists status text not null default 'new';
alter table inquiries add column if not exists source text not null default 'website';
alter table inquiries add column if not exists notes text not null default '';
alter table inquiries add column if not exists follow_up_on date;
alter table inquiries add column if not exists updated_at timestamptz;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'inquiries_status_check') then
    alter table inquiries add constraint inquiries_status_check check (status in ('new', 'contacted', 'visit', 'negotiating', 'won', 'lost'));
  end if;
end $$;
create index if not exists inquiries_status_idx on inquiries (status);
alter table properties add column if not exists featured boolean not null default false;
alter table properties add column if not exists admin_notes text not null default '';

-- CRM v2: activity timeline per enquiry, and deal value / close date for revenue reporting
create table if not exists crm_activities (
  id bigint generated always as identity primary key,
  inquiry_id bigint not null references inquiries(id) on delete cascade,
  kind text not null default 'note',
  body text not null default '',
  created_at timestamptz not null default now()
);
create index if not exists crm_activities_inquiry_idx on crm_activities (inquiry_id, created_at desc);
alter table crm_activities enable row level security;
alter table inquiries add column if not exists deal_kind text;
alter table inquiries add column if not exists deal_value numeric;
alter table inquiries add column if not exists closed_at timestamptz;

-- Testimonials, managed from the admin console and shown on the website once at least one is published
create table if not exists testimonials (
  id bigint generated always as identity primary key,
  name text not null,
  title text default '',
  tag text default '',
  quote text not null,
  rating int not null default 5,
  published boolean not null default true,
  created_at timestamptz not null default now()
);
alter table testimonials enable row level security;

-- Public storage bucket for listing photos (same as creating "property-images" in the dashboard)
insert into storage.buckets (id, name, public) values ('property-images', 'property-images', true) on conflict (id) do nothing;

-- Seed with the three testimonials currently on the site (only if the table is empty)
insert into testimonials (name, title, tag, quote)
select * from (values
  ('Anirban Bandyopadhyay', 'Newcomer to Bangalore', 'Rented a home', 'As a newcomer to Bangalore, that too from outside the country, I was looking for a trusted and efficient broker to find a rental home. Out of 5-6 brokers I worked with, Sajjad turned out to be the most efficient and reliable person. He''s always available on call. He and his associates are courteous, hardworking and very sensitive to the customers'' need. Sajjad helped me in finding the right home I was looking for. He was very meticulous in screening all the legal documents and agreement terms and continued assisting me in settling even after the deal was signed and he was paid his due. I''ll strongly recommend Sajjad to anyone expecting quality service from a broker.'),
  ('Suresh Menon', 'Kochi', 'Sold in St Johns Wood', 'It was a pleasure dealing with you in disposing off my apartment in St Johns Wood last year. Being based in Kochi, I was apprehensive that it would take multiple trips and a lot of effort. It turned out to be a dream that you could identify a suitable buyer and all the paper was done by you that I needed to make only a half day visit for registration. Truly top class service! Thanks and keep it up.'),
  ('Dr. Jayan Thomas', 'Kannur, Kerala', 'Bought in St Johns Wood', 'My association with Sajjad was since 2013, when I decided to buy a flat at St. Johns Wood, Bangalore. He always gave me the right advice at the right moment. Because of him, I was able to become the proud owner of an apartment in Bangalore. Even to this day, whenever I call him, he readily agrees to all my requests. I could readily recommend him to anyone. Mr. Sajjad is a good person with integrity and honesty. I wish him all the best in all his endeavours.')
) as v(name, title, tag, quote)
where not exists (select 1 from testimonials);

