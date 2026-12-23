-- Avoid overlapping SELECT policies: the published-content policy already lets
-- admins read every row, so admin write policies should not also include SELECT.
drop policy if exists "Admins manage subjects" on public.subjects;
create policy "Admins insert subjects" on public.subjects
  for insert to authenticated with check ((select private.is_admin()));
create policy "Admins update subjects" on public.subjects
  for update to authenticated using ((select private.is_admin()))
  with check ((select private.is_admin()));
create policy "Admins delete subjects" on public.subjects
  for delete to authenticated using ((select private.is_admin()));

drop policy if exists "Admins manage topics" on public.topics;
create policy "Admins insert topics" on public.topics
  for insert to authenticated with check ((select private.is_admin()));
create policy "Admins update topics" on public.topics
  for update to authenticated using ((select private.is_admin()))
  with check ((select private.is_admin()));
create policy "Admins delete topics" on public.topics
  for delete to authenticated using ((select private.is_admin()));

drop policy if exists "Admins manage questions" on public.questions;
create policy "Admins insert questions" on public.questions
  for insert to authenticated with check ((select private.is_admin()));
create policy "Admins update questions" on public.questions
  for update to authenticated using ((select private.is_admin()))
  with check ((select private.is_admin()));
create policy "Admins delete questions" on public.questions
  for delete to authenticated using ((select private.is_admin()));

drop policy if exists "Admins manage learning resources" on public.learning_resources;
create policy "Admins insert learning resources" on public.learning_resources
  for insert to authenticated with check ((select private.is_admin()));
create policy "Admins update learning resources" on public.learning_resources
  for update to authenticated using ((select private.is_admin()))
  with check ((select private.is_admin()));
create policy "Admins delete learning resources" on public.learning_resources
  for delete to authenticated using ((select private.is_admin()));
