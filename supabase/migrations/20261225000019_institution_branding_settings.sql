-- Institution branding and contact settings with least-privilege storage access.
alter table public.institutions
  add column logo_path text,
  add column contact_phone text,
  add column contact_email text,
  add column website_url text,
  add column address text;

alter table public.institutions
  add constraint institutions_contact_phone_length
    check (contact_phone is null or length(contact_phone)<=40),
  add constraint institutions_contact_email_length
    check (contact_email is null or length(contact_email)<=254),
  add constraint institutions_website_url_length
    check (website_url is null or length(website_url)<=300),
  add constraint institutions_address_length
    check (address is null or length(address)<=500),
  add constraint institutions_logo_path_scope
    check (
      logo_path is null
      or (
        length(logo_path)<=180
        and cardinality(string_to_array(logo_path,'/'))=2
        and split_part(logo_path,'/',1)=id::text
        and split_part(logo_path,'/',2) in ('logo.jpg','logo.png','logo.webp')
      )
    );

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values (
  'institution-logos','institution-logos',true,3145728,
  array['image/jpeg','image/png','image/webp']
)
on conflict (id) do update
set public=true,file_size_limit=excluded.file_size_limit,
    allowed_mime_types=excluded.allowed_mime_types;

create policy institution_logos_admin_insert on storage.objects
for insert to authenticated
with check (
  bucket_id='institution-logos'
  and cardinality(storage.foldername(name))=1
  and split_part(name,'/',2) in ('logo.jpg','logo.png','logo.webp')
  and private.has_institution_role(
    split_part(name,'/',1)::uuid,array['institution_admin','school_admin']
  )
);

create policy institution_logos_admin_update on storage.objects
for update to authenticated
using (
  bucket_id='institution-logos'
  and cardinality(storage.foldername(name))=1
  and split_part(name,'/',2) in ('logo.jpg','logo.png','logo.webp')
  and private.has_institution_role(
    split_part(name,'/',1)::uuid,array['institution_admin','school_admin']
  )
)
with check (
  bucket_id='institution-logos'
  and cardinality(storage.foldername(name))=1
  and split_part(name,'/',2) in ('logo.jpg','logo.png','logo.webp')
  and private.has_institution_role(
    split_part(name,'/',1)::uuid,array['institution_admin','school_admin']
  )
);

create policy institution_logos_admin_delete on storage.objects
for delete to authenticated
using (
  bucket_id='institution-logos'
  and cardinality(storage.foldername(name))=1
  and split_part(name,'/',2) in ('logo.jpg','logo.png','logo.webp')
  and private.has_institution_role(
    split_part(name,'/',1)::uuid,array['institution_admin','school_admin']
  )
);

create policy institutions_admin_update on public.institutions
for update to authenticated
using (private.has_institution_role(id,array['institution_admin','school_admin']))
with check (private.has_institution_role(id,array['institution_admin','school_admin']));

revoke insert,update,delete on public.institutions from public,anon,authenticated;
grant update(name,timezone,country_code,logo_path,contact_phone,contact_email,website_url,address)
  on public.institutions to authenticated;

create or replace function private.touch_institution_updated_at()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists institutions_touch_updated_at on public.institutions;
create trigger institutions_touch_updated_at
before update on public.institutions
for each row execute function private.touch_institution_updated_at();

revoke all on function private.touch_institution_updated_at()
  from public,anon,authenticated;
