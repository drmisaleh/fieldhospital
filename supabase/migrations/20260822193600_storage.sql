-- Phase 1 schema design: storage buckets, mirroring storage.rules exactly
-- (that file, unlike firestore.rules, does cover its whole domain — both
-- paths map 1:1 onto FirebaseStorageService's two call sites).

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'attachments',
  'attachments',
  false,
  15 * 1024 * 1024, -- 15MB, matches storage.rules
  array['image/*', 'application/pdf']
);

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'profiles',
  'profiles',
  false,
  5 * 1024 * 1024, -- 5MB, matches storage.rules
  array['image/*']
);

-- storage.rules granted read/write to any authenticated user with no role
-- distinction on either path — preserved as-is here rather than inventing a
-- stricter policy the original never had.
create policy attachments_select on storage.objects for select
  using (bucket_id = 'attachments' and auth.uid() is not null);
create policy attachments_write on storage.objects for insert
  with check (bucket_id = 'attachments' and auth.uid() is not null);
create policy attachments_update on storage.objects for update
  using (bucket_id = 'attachments' and auth.uid() is not null);
create policy attachments_delete on storage.objects for delete
  using (bucket_id = 'attachments' and auth.uid() is not null);

create policy profile_photos_select on storage.objects for select
  using (bucket_id = 'profiles' and auth.uid() is not null);
create policy profile_photos_write on storage.objects for insert
  with check (bucket_id = 'profiles' and auth.uid() is not null);
create policy profile_photos_update on storage.objects for update
  using (bucket_id = 'profiles' and auth.uid() is not null);
create policy profile_photos_delete on storage.objects for delete
  using (bucket_id = 'profiles' and auth.uid() is not null);
