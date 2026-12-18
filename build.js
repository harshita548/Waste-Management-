// Copies src/index.html to dist/ and inserts the public Supabase settings.
const fs = require('fs');
const stop = m => { console.error('BUILD STOPPED: ' + m); process.exit(1); };

// Tolerates common paste mistakes: spaces, quotes, or "NAME=value".
const read = name => (process.env[name] || '').trim()
  .replace(new RegExp('^' + name + '\\s*=\\s*'), '')
  .replace(/^["'`<\s]+|["'`>\s]+$/g, '');
const missing = name => stop(name + ' is not available to this build (Vercel environment: ' + (process.env.VERCEL_ENV || 'local') +
  '). Supabase variable names found: ' + (Object.keys(process.env).filter(k => /supabase/i.test(k)).map(k => JSON.stringify(k)).join(', ') || 'none') +
  '. Check the name, the environment it is assigned to, then redeploy.');

let url = read('SUPABASE_URL');
const key = read('SUPABASE_PUBLISHABLE_KEY');
if (!url) missing('SUPABASE_URL');

let parsed;
try { parsed = new URL(url); } catch (e) { stop('SUPABASE_URL is set but is not a web address. It must look like https://<project-ref>.supabase.co'); }
if (parsed.protocol !== 'https:') stop('SUPABASE_URL is set but does not start with https://');
if (/(^|\.)supabase\.com$/i.test(parsed.hostname)) stop('SUPABASE_URL is a dashboard address. Use the Project URL ending in .supabase.co');
if (!parsed.hostname.includes('.') || !/^\/((rest|auth)\/v1\/?)?$/.test(parsed.pathname)) stop('SUPABASE_URL is set but is not a Project URL. It must look like https://<project-ref>.supabase.co');
url = parsed.origin;
if (!key) missing('SUPABASE_PUBLISHABLE_KEY');

// Only public keys may reach the browser.
let publicKey = /^sb_publishable_[\w-]+$/.test(key);
if (!publicKey && key.split('.').length === 3) {
  try { publicKey = JSON.parse(Buffer.from(key.split('.')[1], 'base64url')).role === 'anon'; } catch (e) {}
}
if (!publicKey) stop('This is not a publishable/anon key. Never use a secret or service_role key here.');

// Find the real app page by its content, so it works in src/ or at the top level.
const line = /^const SUPABASE_URL=.*$/m;
const isApp = f => { try { const t = fs.readFileSync(f, 'utf8'); return line.test(t) && t.includes('function loginView'); } catch (e) { return false; } };
const walk = dir => fs.readdirSync(dir, { withFileTypes: true }).flatMap(d => {
  const p = dir === '.' ? d.name : dir + '/' + d.name;
  if (['node_modules', 'dist', '.git', '.vercel'].includes(d.name)) return [];
  return d.isDirectory() ? walk(p) : /\.html?$/i.test(d.name) ? [p] : [];
});
let file = ['src/index.html', 'index.html'].find(isApp);
if (!file) {
  const found = walk('.').filter(isApp);
  if (found.length !== 1) stop((found.length ? 'More than one copy of the app was found: ' + found.join(', ') + '. Keep only src/index.html.'
    : 'The website file (index.html) is not in the repository. HTML files found: ' + (walk('.').join(', ') || 'none') + '. Upload src/index.html to GitHub.'));
  file = found[0];
}
const config = 'const SUPABASE_URL=' + JSON.stringify(url) + ', SUPABASE_ANON_KEY=' + JSON.stringify(key) + ';';
fs.mkdirSync('dist', { recursive: true });
fs.writeFileSync('dist/index.html', fs.readFileSync(file, 'utf8').replace(line, () => config));
console.log('Built dist/index.html from ' + file);
