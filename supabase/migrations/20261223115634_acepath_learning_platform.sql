-- ACE Path learning platform: auth profiles, curriculum, quizzes, progress, resources.
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;
grant usage on schema private to anon, authenticated;

create table if not exists public.user_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null check (char_length(full_name) between 1 and 80),
  gender text not null default 'Prefer not to say' check (gender in ('Male','Female','Other','Prefer not to say')),
  grade smallint not null default 9 check (grade between 9 and 12),
  role text not null default 'student' check (role in ('student','admin')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.subjects (
  id uuid primary key default gen_random_uuid(),
  code text not null unique, name text not null, description text not null default '',
  icon text not null default '📚', sort_order smallint not null default 0,
  is_published boolean not null default false, created_at timestamptz not null default now()
);
create table if not exists public.topics (
  id uuid primary key default gen_random_uuid(), topic_code text not null unique,
  subject_id uuid not null references public.subjects(id) on delete cascade,
  title text not null, content text not null, sort_order smallint not null default 0,
  is_published boolean not null default false, created_at timestamptz not null default now()
);
create table if not exists public.questions (
  id uuid primary key default gen_random_uuid(), question_code text not null unique,
  subject_id uuid not null references public.subjects(id) on delete cascade,
  topic_id uuid references public.topics(id) on delete set null,
  prompt text not null, options text[] not null check (cardinality(options) between 2 and 6),
  sort_order smallint not null default 0, is_published boolean not null default false,
  created_at timestamptz not null default now()
);
create table if not exists private.question_answer_keys (
  question_id uuid primary key references public.questions(id) on delete cascade,
  correct_index smallint not null check (correct_index >= 0), explanation text not null
);
create table if not exists public.question_attempts (
  id uuid primary key default gen_random_uuid(), user_id uuid not null references auth.users(id) on delete cascade,
  question_id uuid not null references public.questions(id) on delete cascade,
  selected_index smallint not null check (selected_index >= 0), is_correct boolean not null,
  created_at timestamptz not null default now()
);
create index if not exists question_attempts_user_created_idx on public.question_attempts(user_id, created_at desc);
create table if not exists public.learner_progress (
  user_id uuid primary key references auth.users(id) on delete cascade,
  attempts integer not null default 0 check (attempts >= 0),
  correct integer not null default 0 check (correct >= 0 and correct <= attempts),
  by_subject jsonb not null default '{}'::jsonb, studied_topics text[] not null default '{}',
  study_days date[] not null default '{}', updated_at timestamptz not null default now()
);
create table if not exists public.learning_resources (
  id uuid primary key default gen_random_uuid(), title text not null, description text not null default '',
  resource_type text not null check (resource_type in ('textbook','past_exam','model_test','worksheet','video','link')),
  grade smallint check (grade between 9 and 12), subject_id uuid references public.subjects(id) on delete set null,
  storage_path text unique, external_url text, is_published boolean not null default false,
  created_by uuid references auth.users(id) on delete set null, created_at timestamptz not null default now(),
  check (storage_path is null or external_url is null)
);

create or replace function private.set_updated_at()
returns trigger language plpgsql set search_path = ''
as $$ begin new.updated_at := now(); return new; end; $$;

create or replace function private.is_admin()
returns boolean language sql stable security definer set search_path = ''
as $$ select exists (select 1 from public.user_profiles p where p.id = (select auth.uid()) and p.role = 'admin'); $$;

create or replace function private.handle_new_user()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare g text; gr smallint; nm text;
begin
  g := case when new.raw_user_meta_data->>'gender' in ('Male','Female','Other','Prefer not to say')
    then new.raw_user_meta_data->>'gender' else 'Prefer not to say' end;
  gr := case when coalesce(new.raw_user_meta_data->>'grade','') ~ '^(9|10|11|12)$'
    then (new.raw_user_meta_data->>'grade')::smallint else 9 end;
  nm := left(coalesce(nullif(trim(new.raw_user_meta_data->>'full_name'),''),split_part(coalesce(new.email,'Learner'),'@',1)),80);
  insert into public.user_profiles(id,full_name,gender,grade) values(new.id,nm,g,gr) on conflict(id) do nothing;
  return new;
end; $$;

revoke all on function private.set_updated_at() from public, anon, authenticated;
revoke all on function private.is_admin() from public;
grant execute on function private.is_admin() to anon, authenticated;
revoke all on function private.handle_new_user() from public, anon, authenticated;

drop trigger if exists on_auth_user_created_acepath on auth.users;
create trigger on_auth_user_created_acepath after insert on auth.users
for each row execute function private.handle_new_user();
drop trigger if exists user_profiles_updated_at on public.user_profiles;
create trigger user_profiles_updated_at before update on public.user_profiles
for each row execute function private.set_updated_at();
drop trigger if exists learner_progress_updated_at on public.learner_progress;
create trigger learner_progress_updated_at before update on public.learner_progress
for each row execute function private.set_updated_at();

alter table public.user_profiles enable row level security;
alter table public.subjects enable row level security;
alter table public.topics enable row level security;
alter table public.questions enable row level security;
alter table public.question_attempts enable row level security;
alter table public.learner_progress enable row level security;
alter table public.learning_resources enable row level security;
alter table private.question_answer_keys enable row level security;

create policy "Read own learner profile" on public.user_profiles for select to authenticated
using (id = (select auth.uid()) or (select private.is_admin()));
create policy "Create own learner profile" on public.user_profiles for insert to authenticated
with check (id = (select auth.uid()) and role = 'student');
create policy "Update own learner profile" on public.user_profiles for update to authenticated
using (id = (select auth.uid()) or (select private.is_admin()))
with check (id = (select auth.uid()) or (select private.is_admin()));

create policy "Read published subjects" on public.subjects for select to anon, authenticated
using (is_published or (select private.is_admin()));
create policy "Admins manage subjects" on public.subjects for all to authenticated
using ((select private.is_admin())) with check ((select private.is_admin()));
create policy "Read published topics" on public.topics for select to anon, authenticated
using ((is_published and exists (select 1 from public.subjects s where s.id=topics.subject_id and s.is_published))
  or (select private.is_admin()));
create policy "Admins manage topics" on public.topics for all to authenticated
using ((select private.is_admin())) with check ((select private.is_admin()));
create policy "Read published questions" on public.questions for select to anon, authenticated
using ((is_published and exists (select 1 from public.subjects s where s.id=questions.subject_id and s.is_published)
  and (topic_id is null or exists (select 1 from public.topics t where t.id=questions.topic_id and t.is_published)))
  or (select private.is_admin()));
create policy "Admins manage questions" on public.questions for all to authenticated
using ((select private.is_admin())) with check ((select private.is_admin()));
create policy "Learners read their own attempts" on public.question_attempts for select to authenticated
using (user_id=(select auth.uid()) or (select private.is_admin()));
create policy "Learners read their own progress" on public.learner_progress for select to authenticated
using (user_id=(select auth.uid()) or (select private.is_admin()));
create policy "Learners create their own progress" on public.learner_progress for insert to authenticated
with check (user_id=(select auth.uid()));
create policy "Learners update their own progress" on public.learner_progress for update to authenticated
using (user_id=(select auth.uid())) with check (user_id=(select auth.uid()));
create policy "Read published resource metadata" on public.learning_resources for select to anon, authenticated
using (is_published or (select private.is_admin()));
create policy "Admins manage learning resources" on public.learning_resources for all to authenticated
using ((select private.is_admin())) with check ((select private.is_admin()));

grant select on public.subjects, public.topics, public.questions, public.learning_resources to anon, authenticated;
grant insert, update, delete on public.subjects, public.topics, public.questions, public.learning_resources to authenticated;
grant select on public.user_profiles to authenticated;
grant insert (id,full_name,gender,grade) on public.user_profiles to authenticated;
grant update (full_name,gender,grade) on public.user_profiles to authenticated;
grant select on public.question_attempts to authenticated;
grant select, insert, update on public.learner_progress to authenticated;
revoke all on private.question_answer_keys from anon, authenticated;

create or replace function public.submit_question_answer(p_question_id uuid,p_selected_index integer)
returns table(is_correct boolean, explanation text, correct_index integer)
language plpgsql security definer set search_path = ''
as $$
declare ci integer; exp text; opts text[]; uid uuid := (select auth.uid());
begin
  if uid is null then raise exception 'Authentication required' using errcode='28000'; end if;
  select k.correct_index,k.explanation,q.options into ci,exp,opts
  from private.question_answer_keys k join public.questions q on q.id=k.question_id
  join public.subjects s on s.id=q.subject_id
  where q.id=p_question_id and q.is_published and s.is_published
    and (q.topic_id is null or exists(select 1 from public.topics t where t.id=q.topic_id and t.is_published));
  if not found then raise exception 'Question is not available' using errcode='P0002'; end if;
  if p_selected_index < 0 or p_selected_index >= cardinality(opts) then
    raise exception 'Selected option is out of range' using errcode='22023';
  end if;
  insert into public.question_attempts(user_id,question_id,selected_index,is_correct)
  values(uid,p_question_id,p_selected_index,p_selected_index=ci);
  return query select (p_selected_index=ci),exp,ci;
end; $$;
revoke all on function public.submit_question_answer(uuid, integer) from public, anon;
grant execute on function public.submit_question_answer(uuid, integer) to authenticated;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('learning-resources','learning-resources',false,31457280,
  array['application/pdf','application/epub+zip','application/msword',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation','image/png','image/jpeg'])
on conflict(id) do update set public=excluded.public,file_size_limit=excluded.file_size_limit,allowed_mime_types=excluded.allowed_mime_types;
create policy "Learners read published learning files" on storage.objects for select to authenticated
using (bucket_id='learning-resources' and exists(
  select 1 from public.learning_resources r where r.storage_path=storage.objects.name and r.is_published));
create policy "Admins manage learning files" on storage.objects for all to authenticated
using (bucket_id='learning-resources' and (select private.is_admin()))
with check (bucket_id='learning-resources' and (select private.is_admin()));

insert into public.subjects(code,name,description,icon,sort_order,is_published) values
('mathematics','Mathematics','Algebra, functions, geometry and mathematical reasoning.','➗',1,true),
('english','English','Grammar, vocabulary, reading comprehension and writing.','🔤',2,true),
('physics','Physics','Motion, forces, energy, waves, electricity and fields.','⚛️',3,true),
('chemistry','Chemistry','Atoms, bonding, reactions, calculations and organic chemistry.','🧪',4,true),
('biology','Biology','Cells, genetics, ecology, organisms and life processes.','🧬',5,true),
('information-technology','Information Technology','Computer systems, software, networks and digital skills.','💻',6,true),
('agriculture','Agriculture','Crop production, soil, livestock and sustainable farming.','🌱',7,true)
on conflict(code) do update set name=excluded.name,description=excluded.description,icon=excluded.icon,sort_order=excluded.sort_order,is_published=excluded.is_published;

insert into public.topics(topic_code,subject_id,title,content,sort_order,is_published) values
('math-algebra',(select id from public.subjects where code='mathematics'),'Algebra and equations','Algebra represents numbers and relationships with symbols. Solve a linear equation by applying the same operation to both sides, then check by substitution.',1,true),
('math-functions',(select id from public.subjects where code='mathematics'),'Functions','A function assigns each input exactly one output. The domain contains allowed inputs and the range contains resulting outputs.',2,true),
('math-trigonometry',(select id from public.subjects where code='mathematics'),'Trigonometry','For right triangles, sin θ = opposite/hypotenuse, cos θ = adjacent/hypotenuse and tan θ = opposite/adjacent.',3,true),
('math-statistics',(select id from public.subjects where code='mathematics'),'Statistics','Mean is the sum divided by the number of values. Median is the middle ordered value. Mode is the most frequent value.',4,true),
('english-parts-of-speech',(select id from public.subjects where code='english'),'Parts of speech','Nouns name people, places or things; verbs express actions; adjectives describe nouns; adverbs modify verbs, adjectives or other adverbs.',1,true),
('english-tenses',(select id from public.subjects where code='english'),'Tenses','Tense indicates time. Simple present describes habits or facts, simple past describes completed actions, and simple future describes later actions.',2,true),
('english-passive-voice',(select id from public.subjects where code='english'),'Passive voice','In passive voice, the receiver becomes the subject. A common pattern is object + suitable form of be + past participle.',3,true),
('english-reading',(select id from public.subjects where code='english'),'Reading comprehension','Identify the main idea and supporting details, use context for unfamiliar words, and distinguish facts from opinions.',4,true),
('physics-motion',(select id from public.subjects where code='physics'),'Motion and kinematics','Displacement is change in position. Velocity is change of displacement per time; acceleration is change of velocity per time. For constant acceleration, v=u+at.',1,true),
('physics-newton-laws',(select id from public.subjects where code='physics'),'Newton laws','The first law describes inertia. The second law is F=ma. The third law states that interacting bodies exert equal and opposite forces.',2,true),
('physics-work-energy',(select id from public.subjects where code='physics'),'Work and energy','Work is W=Fd cos θ. Kinetic energy is ½mv² and gravitational potential energy near Earth is mgh.',3,true),
('physics-waves',(select id from public.subjects where code='physics'),'Waves','A wave transfers energy without overall matter transfer. Wave speed is v=fλ, where f is frequency and λ is wavelength.',4,true),
('chemistry-atomic-structure',(select id from public.subjects where code='chemistry'),'Atomic structure','Atoms contain protons and neutrons in the nucleus and electrons around it. Atomic number equals the number of protons.',1,true),
('chemistry-bonding',(select id from public.subjects where code='chemistry'),'Chemical bonding','Ionic bonding involves electron transfer and attraction between ions. Covalent bonding involves sharing electron pairs.',2,true),
('chemistry-equations',(select id from public.subjects where code='chemistry'),'Chemical equations','A balanced equation has the same number of each atom on both sides. Change coefficients, not formula subscripts.',3,true),
('chemistry-acids-bases',(select id from public.subjects where code='chemistry'),'Acids and bases','Acids donate hydrogen ions; bases accept hydrogen ions or produce hydroxide ions in water. The pH scale measures acidity.',4,true),
('biology-cell-structure',(select id from public.subjects where code='biology'),'Cell structure','The cell is the basic unit of life. The membrane regulates movement, the nucleus contains genetic material, and mitochondria are sites of aerobic respiration.',1,true),
('biology-cell-division',(select id from public.subjects where code='biology'),'Cell division','Mitosis produces two genetically similar cells for growth and repair. Meiosis produces cells with half the chromosome number.',2,true),
('biology-genetics',(select id from public.subjects where code='biology'),'Genetics','Genes are hereditary units made of DNA. Genotype is genetic makeup; phenotype is observable characteristics.',3,true),
('biology-ecology',(select id from public.subjects where code='biology'),'Ecology','An ecosystem includes organisms and their environment. Producers make food, consumers feed on organisms, and decomposers break down dead matter.',4,true),
('it-computer-systems',(select id from public.subjects where code='information-technology'),'Computer systems','A computer system includes hardware and software. Hardware is physical equipment; software is the set of programs.',1,true),
('it-input-output',(select id from public.subjects where code='information-technology'),'Input and output devices','Input devices enter data, such as keyboards. Output devices present information, such as monitors and printers.',2,true),
('it-networks',(select id from public.subjects where code='information-technology'),'Networks and internet','A network connects devices to share data and resources. The internet connects networks using standard protocols.',3,true),
('it-data-information',(select id from public.subjects where code='information-technology'),'Data and information','Data are raw facts. Information is data processed and organized to be useful.',4,true),
('agriculture-crop-production',(select id from public.subjects where code='agriculture'),'Crop production','Crop production includes land preparation, seed selection, planting, crop management and harvesting.',1,true),
('agriculture-soil',(select id from public.subjects where code='agriculture'),'Soil management','Soil supports plants with anchorage, water and nutrients. Good management maintains fertility and reduces erosion.',2,true),
('agriculture-nutrients',(select id from public.subjects where code='agriculture'),'Plant nutrients','Plants need nutrients. Nitrogen supports leafy growth, phosphorus supports energy transfer and roots, and potassium supports plant processes.',3,true),
('agriculture-livestock',(select id from public.subjects where code='agriculture'),'Livestock management','Good livestock management includes suitable housing, feed, clean water, health care and responsible breeding.',4,true)
on conflict(topic_code) do update set subject_id=excluded.subject_id,title=excluded.title,content=excluded.content,sort_order=excluded.sort_order,is_published=excluded.is_published;

insert into public.questions(question_code,subject_id,topic_id,prompt,options,sort_order,is_published)
select v.code,s.id,t.id,v.prompt,v.options,v.n,true from (values
('math-q1','mathematics','math-algebra','Solve: 3x + 5 = 20.',array['x = 3','x = 5','x = 7','x = 15']::text[],1),
('math-q2','mathematics','math-statistics','What is the median of 2, 4, 7, 9, 10?',array['4','7','8','9']::text[],2),
('math-q3','mathematics','math-trigonometry','In a right triangle, sin θ is:',array['Adjacent/hypotenuse','Opposite/hypotenuse','Opposite/adjacent','Hypotenuse/opposite']::text[],3),
('english-q1','english','english-tenses','Choose the correct sentence.',array['She go to school every day.','She goes to school every day.','She going to school every day.','She gone to school every day.']::text[],1),
('english-q2','english','english-passive-voice','Choose the passive form: The boy kicked the ball.',array['The ball kicked the boy.','The ball was kicked by the boy.','The ball is kicking the boy.','The boy was kicked the ball.']::text[],2),
('english-q3','english','english-parts-of-speech','Which word is an adjective?',array['Quickly','Beauty','Beautiful','Run']::text[],3),
('physics-q1','physics','physics-motion','The SI unit of acceleration is:',array['m/s','m/s²','kg m/s','N']::text[],1),
('physics-q2','physics','physics-newton-laws','Newton second law is expressed as:',array['P = mv','F = ma','W = mg','V = IR']::text[],2),
('physics-q3','physics','physics-waves','A wave has frequency 5 Hz and wavelength 2 m. Its speed is:',array['2.5 m/s','7 m/s','10 m/s','15 m/s']::text[],3),
('chemistry-q1','chemistry','chemistry-atomic-structure','Atomic number is the number of:',array['Neutrons','Protons','Protons + neutrons','Electron shells']::text[],1),
('chemistry-q2','chemistry','chemistry-bonding','Which bond involves sharing electrons?',array['Ionic','Covalent','Metallic only','Hydrogen']::text[],2),
('chemistry-q3','chemistry','chemistry-acids-bases','What is the pH of a neutral solution at 25°C?',array['0','5','7','14']::text[],3),
('biology-q1','biology','biology-cell-structure','Which organelle is associated with aerobic respiration?',array['Ribosome','Mitochondrion','Vacuole','Cell wall']::text[],1),
('biology-q2','biology','biology-cell-division','Mitosis normally produces:',array['Four haploid cells','Two similar daughter cells','One cell','Gametes only']::text[],2),
('biology-q3','biology','biology-ecology','Organisms that make their own food are called:',array['Consumers','Decomposers','Producers','Predators']::text[],3),
('it-q1','information-technology','it-input-output','Which of the following is an input device?',array['Monitor','Printer','Keyboard','Speaker']::text[],1),
('it-q2','information-technology','it-computer-systems','The physical parts of a computer are called:',array['Software','Hardware','Data','Programs']::text[],2),
('it-q3','information-technology','it-data-information','Raw facts that have not been processed are:',array['Information','Knowledge','Data','Output']::text[],3),
('agri-q1','agriculture','agriculture-nutrients','Which plant nutrient is strongly associated with leafy growth?',array['Nitrogen','Sodium','Chlorine','Lead']::text[],1),
('agri-q2','agriculture','agriculture-soil','A major purpose of soil conservation is to:',array['Increase erosion','Reduce soil loss','Remove all organisms','Prevent water entry']::text[],2),
('agri-q3','agriculture','agriculture-livestock','Which is essential for healthy livestock?',array['No clean water','Suitable feed and clean water','No shelter','Irregular care']::text[],3)
) v(code,subject_code,topic_code,prompt,options,n)
join public.subjects s on s.code=v.subject_code join public.topics t on t.topic_code=v.topic_code
on conflict(question_code) do update set subject_id=excluded.subject_id,topic_id=excluded.topic_id,prompt=excluded.prompt,options=excluded.options,sort_order=excluded.sort_order,is_published=excluded.is_published;

insert into private.question_answer_keys(question_id,correct_index,explanation)
select q.id,v.correct,v.explanation from (values
('math-q1',1,'Subtract 5 from both sides: 3x=15, then divide by 3.'),
('math-q2',1,'The middle value of the ordered list is 7.'),
('math-q3',1,'Sine equals opposite divided by hypotenuse.'),
('english-q1',1,'With she in the simple present, the verb takes -s.'),
('english-q2',1,'Use was plus the past participle kicked.'),
('english-q3',2,'Beautiful describes a noun, so it is an adjective.'),
('physics-q1',1,'Acceleration is change in velocity per time, measured in m/s².'),
('physics-q2',1,'Newton second law is resultant force equals mass times acceleration.'),
('physics-q3',2,'Wave speed v=fλ=5×2=10 m/s.'),
('chemistry-q1',1,'Atomic number is defined as the number of protons.'),
('chemistry-q2',1,'Covalent bonds form when atoms share electron pairs.'),
('chemistry-q3',2,'Neutral water has pH 7 at 25°C.'),
('biology-q1',1,'Mitochondria are major sites of aerobic respiration.'),
('biology-q2',1,'Mitosis normally makes two similar daughter cells.'),
('biology-q3',2,'Producers make organic food and form the base of food chains.'),
('it-q1',2,'A keyboard is used to enter data.'),
('it-q2',1,'Hardware refers to the physical components of a computer.'),
('it-q3',2,'Data are raw facts before processing.'),
('agri-q1',0,'Nitrogen supports proteins, chlorophyll and leafy vegetative growth.'),
('agri-q2',1,'Soil conservation reduces erosion and soil loss.'),
('agri-q3',1,'Suitable feed and clean water are essential for animal health.')
) v(code,correct,explanation) join public.questions q on q.question_code=v.code
on conflict(question_id) do update set correct_index=excluded.correct_index,explanation=excluded.explanation;

insert into public.learning_resources(title,description,resource_type,grade,is_published) values
('Grade 12 Model Examination — upload pending','Demo record. An administrator can attach an authorized PDF and publish it.','model_test',12,false),
('Grade 11 Digital Textbook — upload pending','Demo record. Attach an authorized textbook before publishing.','textbook',11,false),
('Previous Entrance Examination — upload pending','Demo record for a past examination paper.','past_exam',12,false)
on conflict do nothing;

revoke all on all tables in schema private from public, anon, authenticated;
revoke all on all sequences in schema private from public, anon, authenticated;
