-- Supabase may apply broad default privileges to public tables. Remove them
-- explicitly, then grant only the operations required by the ACE Path client.
revoke all privileges on all tables in schema public from anon, authenticated;
revoke all privileges on all sequences in schema public from anon, authenticated;

grant select on public.subjects, public.topics, public.questions, public.learning_resources to anon, authenticated;
grant insert, update, delete on public.subjects, public.topics, public.questions, public.learning_resources to authenticated;

grant select on public.user_profiles to authenticated;
grant insert (id, full_name, gender, grade) on public.user_profiles to authenticated;
grant update (full_name, gender, grade) on public.user_profiles to authenticated;

grant select on public.question_attempts to authenticated;
grant select, insert, update on public.learner_progress to authenticated;

-- No direct learner write path exists for answer keys or quiz attempts.
revoke all privileges on public.question_attempts from anon, authenticated;
grant select on public.question_attempts to authenticated;
revoke all privileges on private.question_answer_keys from public, anon, authenticated;

-- Keep RPC available only to signed-in sessions; function body checks auth.uid().
revoke all on function public.submit_question_answer(uuid, integer) from public, anon;
grant execute on function public.submit_question_answer(uuid, integer) to authenticated;
