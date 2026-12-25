-- Resolve pgcrypto.digest from Supabase's extensions schema during secure
-- student registration. Keep the service helper private; the trigger owner invokes it.
alter function public.register_student(
  uuid,text,text,uuid,uuid,text,date,uuid
) set search_path = public,private,auth,extensions,pg_temp;

revoke all on function private.ensure_teacher_assignment(
  uuid,uuid,uuid,uuid,uuid
) from public,anon,authenticated;

-- Remove any table-wide update privilege before granting only supported
-- mutable columns for question banks.
revoke update on public.question_banks from anon,authenticated;
grant update(name,description,visibility,status)
  on public.question_banks to authenticated;
