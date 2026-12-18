# Publish on Vercel

## 1. Check Supabase
- `supabase/schema.sql` has already been run; do not run it again.
- Authentication → Sign In / Providers: Email on, "Allow new users to sign up" off.
- Use strong passwords for every account, including demo accounts. Demo users can see all records.

## 2. Put the project on GitHub
1. Unzip `zp-site.zip`.
2. On github.com create a **Private** repository.
3. Choose "uploading an existing file", drag in everything **inside** the `zp-site` folder, then Commit.
   `package.json` and `vercel.json` must be at the top level.

## 3. Import into Vercel
1. Sign in at vercel.com with GitHub → Add New → Project → Import your repository.
2. Framework Preset: **Other**. Leave Root Directory and build settings as they are.
3. Add two Environment Variables:
   - `SUPABASE_URL` = your Project URL (Supabase → Project Settings → API)
   - `SUPABASE_PUBLISHABLE_KEY` = the key starting `sb_publishable_`
4. Click Deploy and copy your address, for example `https://your-site.vercel.app`.

## 4. Tell Supabase your address
Authentication → URL Configuration:
- Site URL: `https://your-site.vercel.app`
- Redirect URLs: add `https://your-site.vercel.app/**`

Password reset links will not return to your site without this.

## 5. Test the live site
- [ ] Sign in as admin, collector and demo user; each lands on the correct screen.
- [ ] Demo user sees no Add, Edit or Done buttons.
- [ ] Dashboard and records load; search, filters and sorting work.
- [ ] As collector: add a unit with a small PDF, mark it Done, check history, download the PDF.
- [ ] Forgot Password email opens your site.
- [ ] Try on a phone using mobile data.

## Later changes
Upload the changed file to GitHub and Vercel redeploys. After changing an environment variable, use Deployments → ⋯ → Redeploy.

## If something fails
- **Build stopped:** the build log names the missing or wrong variable.
- **"Cannot reach the server":** open `<Project URL>/auth/v1/health` on the same network. If it does not load, the network or the Supabase project is the problem, not Vercel.
- **"Incorrect email or password":** check the user under Authentication → Users.
