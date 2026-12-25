# Institution user invitations

The Flutter institution-members screen sends invitations through the
`invite_institution_member` Supabase Edge Function. The function validates the
caller session and active `institution_admin` membership before using the
server-side Auth Admin API. The service-role key is read only from the Edge
Function environment; it must never be added to Flutter configuration or Git.

## Deploy

1. Link the Supabase project and apply the repository migrations:
   `supabase link --project-ref <project-ref>`
   `supabase db push`
2. Deploy the Edge Function:
   `supabase functions deploy invite_institution_member`
3. In the Supabase Auth URL Configuration, set the production Site URL and add
   the app's callback URL to the allowed redirect URLs.
4. Configure the optional Edge Function secret
   `AUTH_INVITE_REDIRECT_URL` to the exact allowed callback destination used
   by the mobile app. Do not commit credentials or service-role keys.
5. Test with a new email address in an institution where the caller is an
   active institution administrator. Confirm the invitation email arrives and
   that the invited user can complete account setup and sign in.

The current invitation flow intentionally handles new email addresses only.
A user already registered in Supabase Auth must be linked through a separate
verified-account workflow; this screen does not silently attach existing
accounts based only on an email string.

Membership changes are audited by the database. A trigger prevents removing,
suspending or demoting the last active institution administrator. To remove
an administrator, add and activate a replacement first.
