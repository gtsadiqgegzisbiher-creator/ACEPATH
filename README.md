# ACE Path — Entrance Exam Preparation

ACE Path is a responsive learning platform for Ethiopian Grades 9–12. It includes the animated introduction, learner onboarding (name → gender → grade), seven core subjects, revision notes, multiple-choice practice, progress tracking and an online account system.

## Repository contents

- `index.html` — responsive ACE Path website.
- `config.js` — public Supabase URL and publishable-key configuration.
- `supabase/migrations/` — learning platform schema, row-level security and demo learning content.
- `tests/smoke.mjs` — static checks and inline JavaScript syntax validation.
- `.github/workflows/ci.yml` — runs tests on pushes and pull requests.

## Supabase setup

Use a **dedicated Supabase project for ACE Path**. Do not reuse Nova Commerce's database.

1. Create a project in the Supabase organization you choose.
2. Apply the SQL migration in `supabase/migrations/` using the Supabase SQL Editor.
3. In Authentication → URL Configuration, set your deployed ACE Path site URL and allowed redirect URLs.
4. Configure Authentication → Providers → Email. If you want instant signup without email verification, turn off **Confirm email**. Otherwise, learners will need to confirm their email before logging in.
5. Copy the Project URL and the public publishable key from Project Settings → API Keys into `config.js`:

   ```js
   window.ACEPATH_CONFIG = {
     url: "https://YOUR_PROJECT_REF.supabase.co",
     publishableKey: "sb_publishable_..."
   };
   ```

   A legacy anon key also works. Never put a service_role or sb_secret key in a browser file or public repository.
6. Register your own learner account. Then promote it to admin in SQL Editor:

   ```sql
   update public.user_profiles set role = 'admin'
   where id = (select id from auth.users where email = 'YOUR_ADMIN_EMAIL');
   ```
   Replace the email and refresh the account session.

## Security and features

- Supabase Auth manages passwords and user sessions; local four-digit PIN accounts have been removed.
- RLS protects learner profiles, quiz attempts and progress by user ID.
- Published subjects, topics, questions and resource metadata are readable by learners.
- Answer keys stay in the non-exposed `private` schema; the authenticated `submit_question_answer` RPC grades answers on the server and stores attempts.
- The `learning-resources` Storage bucket is private. Admins manage files and learners receive time-limited signed URLs for published materials.
- The browser uses a publishable/anon key only. Do not expose service credentials.

## Run locally

```bash
npm test
npx serve .
```

This is a static website. Supabase must be configured in `config.js` for online registration, login, quiz grading, resources and cloud progress.

## Deployment and launch checklist

Deploy the repository root to Vercel or another static host, then set the final domain in Supabase Auth URL Configuration. Before a public launch, enable leaked-password protection, review Supabase Security Advisor, configure recovery and backups, test file access and rate limits, and publish privacy/contact information. The included learning notes and questions are starter demo material, not a complete official curriculum or a replacement for approved textbooks and examinations. Upload only learning materials you have permission to distribute.


## Vercel deployment

1. In Vercel, choose **Add New → Project** and import `gtsadiqgegzisbiher-creator/ACEPATH`.
2. Framework preset: **Other**. Root directory: `./`. No build command is needed for this static HTML site; the output directory can be left as the project root (or `.`).
3. Deploy. The Supabase browser URL and publishable key are already set in `config.js`.
4. In Supabase Authentication → URL Configuration, add the Vercel production URL to the Site URL and Redirect URLs (for example, `https://YOUR-ACEPATH-DOMAIN.vercel.app/**`).
5. For the requested instant email/password signup, open Authentication → Sign In / Providers → Email and turn **Confirm email** off. This dashboard setting is not changed by the SQL migration. Keep strong passwords and enable leaked-password protection when available.
6. After deployment, test account creation, login, quiz submissions, progress reload and resource downloads on the Vercel URL.

The Supabase project for this repository is `psfvhdhfgxapxwrcatxh` in `ap-south-1`. It is separate from Nova Commerce.
