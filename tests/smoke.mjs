import assert from 'node:assert/strict';
import { readFileSync, writeFileSync, unlinkSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const html = readFileSync(new URL('../index.html', import.meta.url), 'utf8');
const config = readFileSync(new URL('../config.js', import.meta.url), 'utf8');
const migration = readFileSync(new URL('../supabase/migrations/20261223115634_acepath_learning_platform.sql', import.meta.url), 'utf8');
const policyMigration = readFileSync(new URL('../supabase/migrations/20261223115741_acepath_admin_policy_optimization.sql', import.meta.url), 'utf8');
const grantsMigration = readFileSync(new URL('../supabase/migrations/20261223115928_acepath_public_grants_hardening.sql', import.meta.url), 'utf8');
const answerPrivacyMigration = readFileSync(new URL('../supabase/migrations/20261223120000_acepath_hide_correct_answer_index.sql', import.meta.url), 'utf8');
assert.match(html, /ACE Path — Entrance Exam Preparation/i);
assert.match(html, /supabase-js@2\.121\.0/);
assert.match(html, /signUp\(/);
assert.match(html, /signInWithPassword\(/);
assert.match(html, /user_profiles/);
assert.match(html, /learner_progress/);
assert.match(html, /submit_question_answer/);
assert.match(html, /Learning library/);
assert.match(html, /publishResource\(/);
assert.match(html, /createSignedUrl\(/);
assert.doesNotMatch(html, /regPin|loginPin|4-digit PIN|acepath_profiles|acepath_active/);
assert.doesNotMatch(html, /correct_index|correctIndex|service_role|sb_secret_/);
assert.match(config, /publishableKey/);
assert.doesNotMatch(config, /service_role\s*[:=]|sb_secret_[A-Za-z0-9]+/);
for (const table of ['user_profiles','subjects','topics','questions','question_attempts','learner_progress','learning_resources']) {
  assert.match(migration, new RegExp('alter table public\\.' + table + ' enable row level security', 'i'), table + ' must enable RLS');
}
assert.match(migration, /create schema if not exists private/i);
assert.match(migration, /private\.question_answer_keys/i);
assert.match(migration, /revoke all on function public\.submit_question_answer\(uuid, integer\) from public, anon/i);
assert.match(migration, /grant execute on function public\.submit_question_answer\(uuid, integer\) to authenticated/i);
assert.match(migration, /learning-resources/i);
assert.match(policyMigration, /Admins insert subjects/i);
assert.match(policyMigration, /Admins update learning resources/i);
assert.doesNotMatch(policyMigration, /for all to authenticated/i);
assert.match(grantsMigration, /revoke all privileges on all tables in schema public from anon, authenticated/i);
assert.match(grantsMigration, /grant update \(full_name, gender, grade\) on public\.user_profiles/i);
assert.match(grantsMigration, /revoke all privileges on public\.question_attempts from anon, authenticated/i);
for (const subject of ['mathematics','english','physics','chemistry','biology','information-technology','agriculture']) {
  assert.match(migration, new RegExp("\\('" + subject + "'"));
}
const inlineScripts = [...html.matchAll(/<script(?:\s[^>]*)?>([\s\S]*?)<\/script>/gi)].map(m => m[1]).filter(s => s.trim());
assert.equal(inlineScripts.length, 1, 'expected one inline application script');
const temp = join(tmpdir(), 'acepath-inline-' + process.pid + '.js');
try {
  writeFileSync(temp, inlineScripts[0]);
  const check = spawnSync(process.execPath, ['--check', temp], { encoding: 'utf8' });
  assert.equal(check.status, 0, check.stderr || check.stdout);
} finally { try { unlinkSync(temp); } catch {} }
await import('./runtime.mjs');

console.log('ACE Path smoke tests passed.');
