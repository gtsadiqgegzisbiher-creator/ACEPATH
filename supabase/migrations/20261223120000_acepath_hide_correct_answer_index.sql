-- Do not return answer-key indexes to browsers. The grader exposes only the
-- correctness result and explanation needed for learner feedback.
drop function if exists public.submit_question_answer(uuid, integer);

create function public.submit_question_answer(
  p_question_id uuid,
  p_selected_index integer
)
returns table(is_correct boolean, explanation text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_correct_index integer;
  v_explanation text;
  v_options text[];
  v_user_id uuid := (select auth.uid());
begin
  if v_user_id is null then
    raise exception 'Authentication required' using errcode = '28000';
  end if;

  select k.correct_index, k.explanation, q.options
    into v_correct_index, v_explanation, v_options
  from private.question_answer_keys k
  join public.questions q on q.id = k.question_id
  join public.subjects s on s.id = q.subject_id
  where q.id = p_question_id and q.is_published and s.is_published
    and (q.topic_id is null or exists (
      select 1 from public.topics t
      where t.id = q.topic_id and t.is_published
    ));

  if not found then
    raise exception 'Question is not available' using errcode = 'P0002';
  end if;

  if p_selected_index < 0 or p_selected_index >= cardinality(v_options) then
    raise exception 'Selected option is out of range' using errcode = '22023';
  end if;

  insert into public.question_attempts(user_id, question_id, selected_index, is_correct)
  values (v_user_id, p_question_id, p_selected_index, p_selected_index = v_correct_index);

  return query select (p_selected_index = v_correct_index), v_explanation;
end;
$$;

revoke all on function public.submit_question_answer(uuid, integer) from public, anon;
grant execute on function public.submit_question_answer(uuid, integer) to authenticated;
