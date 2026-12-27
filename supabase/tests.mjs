// Checks the migration against a real Postgres engine with a stand-in for Supabase's auth schema.
// PGlite is not a dependency of this repository. See ACCOUNTS.md for how to run this.
import { readFileSync } from 'node:fs'
import { createRequire } from 'node:module'
import { pathToFileURL } from 'node:url'
import assert from 'node:assert/strict'

const require = createRequire(pathToFileURL((process.env.PGLITE_DIR ?? process.cwd()) + '/'))
const { PGlite } = await import(pathToFileURL(require.resolve('@electric-sql/pglite')))
const db = new PGlite()
const A = 'aaaaaaaa-0000-4000-8000-000000000001', B = 'bbbbbbbb-0000-4000-8000-000000000002'

await db.exec(`
  create role anon nologin; create role authenticated nologin;
  create schema auth;
  create table auth.users (id uuid primary key, email text, email_confirmed_at timestamptz);
  create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
  grant usage on schema auth, public to anon, authenticated;
  -- Supabase projects have granted new public objects to both roles by default. The migration must undo that.
  alter default privileges in schema public grant all on tables to anon, authenticated;
  alter default privileges in schema public grant execute on functions to anon, authenticated;
  insert into auth.users values ('${A}'), ('${B}');
  -- Like the dashboard, run the migration as an owner that is not a superuser.
  create role project_owner nologin; grant all on schema public, auth to project_owner; grant all on auth.users to project_owner;
  alter default privileges for role project_owner in schema public grant all on tables to anon, authenticated;
  alter default privileges for role project_owner in schema public grant execute on functions to anon, authenticated;
  set role project_owner;
`)
await db.exec(readFileSync(new URL('./migrations/20261226000000_training_snapshots.sql', import.meta.url), 'utf8'))
// Stand-ins for Vault and pg_net, which PGlite does not have.
await db.exec(`reset role;
  create schema vault; create table vault.decrypted_secrets (name text, decrypted_secret text);
  create schema net; create table net.sent (url text, body jsonb, headers jsonb);
  create function net.http_post(url text, body jsonb, headers jsonb) returns bigint language sql as $$ insert into net.sent values (url, body, headers); select 1::bigint $$;`)
await db.exec(readFileSync(new URL('./migrations/20261227000000_welcome_email.sql', import.meta.url), 'utf8').replace('create extension if not exists pg_net;', ''))

const as = (role, user, sql, values) => db.transaction(async tx => {
  await tx.query(`select set_config('request.jwt.claim.sub', $1, true)`, [user ?? ''])
  await tx.exec(`set local role ${role}`)
  return (await tx.query(sql, values)).rows
})
const backup = (n = 1) => JSON.stringify({ format: 'setline-backup', version: 1, n })
const save = (user, revision, payload = backup(), role = 'authenticated') =>
  as(role, user, 'select public.save_training_snapshot($1, $2::jsonb) as saved', [revision, payload]).then(rows => rows[0].saved)
const code = wanted => error => { assert.equal(error.code, wanted, error.message); return true }
let count = 0
const test = async (name, run) => { await run(); count++; console.log('ok', name) }

await test('first save creates revision 1 and later saves count up', async () => {
  assert.equal((await save(A, 0)).revision, 1)
  assert.equal((await save(A, 1, backup(2))).revision, 2)
  assert.match((await save(A, 2, backup(3))).updated_at, /^\d{4}-\d\d-\d\dT/)
})
await test('stale, repeated, future and missing revisions are refused and change nothing', async () => {
  for (const revision of [0, 1, 2, 9, -1, null]) await assert.rejects(save(A, revision, backup(99)), code('PT409'))
  const [row] = await as('authenticated', A, 'select revision, payload from public.training_snapshots')
  assert.equal(row.revision, 3); assert.equal(row.payload.n, 3)
  await assert.rejects(save(B, 1), code('PT409'))
})
await test('people only reach their own row', async () => {
  await save(B, 0, backup(7))
  for (const [me, other] of [[A, B], [B, A]]) {
    const rows = await as('authenticated', me, 'select user_id from public.training_snapshots')
    assert.deepEqual(rows.map(r => r.user_id), [me])
    assert.equal((await as('authenticated', me, 'update public.training_snapshots set revision = 50 where user_id = $1 returning 1', [other])).length, 0)
    assert.equal((await as('authenticated', me, 'delete from public.training_snapshots where user_id = $1 returning 1', [other])).length, 0)
    await assert.rejects(as('authenticated', me, 'update public.training_snapshots set user_id = $1 where user_id = $2', [other, me]), code('42501'))
  }
  await as('authenticated', B, 'delete from public.training_snapshots')
  await assert.rejects(as('authenticated', A, 'insert into public.training_snapshots values ($1, 1, $2)', [B, backup()]), code('42501'))
  assert.equal((await db.query('select count(*)::int n from public.training_snapshots')).rows[0].n, 1)
})
await test('anon and a missing user are refused everywhere', async () => {
  for (const sql of ['select * from public.training_snapshots', 'delete from public.training_snapshots', 'truncate public.training_snapshots',
    `insert into public.training_snapshots values ('${B}', 1, '{}')`, 'select public.delete_account()']) await assert.rejects(as('anon', null, sql), code('42501'))
  await assert.rejects(save(null, 0, backup(), 'anon'), code('42501'))
  await assert.rejects(save(A, 0, backup(), 'anon'), code('42501'))
  await assert.rejects(save(null, 0), code('42501'))
  await assert.rejects(as('authenticated', null, 'select public.delete_account()'), code('42501'))
  assert.equal((await as('authenticated', null, 'select * from public.training_snapshots')).length, 0)
})
await test('signed-in people cannot truncate or touch auth.users', async () => {
  await assert.rejects(as('authenticated', A, 'truncate public.training_snapshots'), code('42501'))
  await assert.rejects(as('authenticated', A, 'delete from auth.users'), code('42501'))
})
await test('payload shape and size are limited', async () => {
  for (const bad of ['[]', '"text"', '{}', '{"format":"other"}']) await assert.rejects(save(B, 0, bad), code('23514'))
  await assert.rejects(save(B, 0, JSON.stringify({ format: 'setline-backup', pad: 'x'.repeat(24 * 1024 * 1024) })), code('23514'))
  assert.equal((await save(B, 0, JSON.stringify({ format: 'setline-backup', pad: 'x'.repeat(20 * 1024 * 1024) }))).revision, 1)
})
await test('delete_account ignores a planted search path and removes only the caller', async () => {
  await db.transaction(async tx => {
    await tx.exec(`create temp table users (id uuid); grant all on users to authenticated`)
    await tx.query(`select set_config('request.jwt.claim.sub', $1, true)`, [A])
    await tx.exec(`set local search_path = pg_temp, auth, public; set local role authenticated; select public.delete_account()`)
  })
  assert.deepEqual((await db.query('select id from auth.users')).rows.map(r => r.id), [B])
  assert.deepEqual((await db.query('select user_id from public.training_snapshots')).rows.map(r => r.user_id), [B])
})
await test('a token that outlives its account cannot save', async () => assert.rejects(save(A, 0), code('23503')))
await test('function settings are pinned', async () => {
  const { rows } = await db.query(`select proname, prosecdef, proconfig from pg_proc where proname in ('delete_account', 'save_training_snapshot') order by 1`)
  assert.deepEqual(rows.map(r => [r.prosecdef, r.proconfig]), [[true, ['search_path=""']], [false, ['search_path=""']]])
})
await test('one welcome email is queued when an address is first confirmed', async () => {
  const C = 'cccccccc-0000-4000-8000-000000000003', D = 'dddddddd-0000-4000-8000-000000000004'
  const sent = async () => (await db.query('select * from net.sent')).rows
  await db.query('insert into auth.users values ($1, $2, null)', [C, 'c@example.com'])
  await db.query('update auth.users set email_confirmed_at = now() where id = $1', [C])
  assert.equal((await sent()).length, 0, 'Nothing is sent before Vault is filled in.')
  await db.exec(`insert into vault.decrypted_secrets values ('welcome_email_url', 'https://example.com/welcome'), ('welcome_email_secret', 'shh');
    update auth.users set email_confirmed_at = null where id = '${C}'`)
  assert.equal((await sent()).length, 0)
  await db.query('update auth.users set email_confirmed_at = now() where id = $1', [C])
  await db.query('update auth.users set email_confirmed_at = now(), email = $2 where id = $1', [C, 'new@example.com'])
  await db.query('insert into auth.users values ($1, $2, now())', [D, 'd@example.com'])
  assert.deepEqual((await sent()).map(r => r.body.email), ['c@example.com', 'd@example.com'])
  assert.equal((await sent())[0].headers['x-welcome-secret'], 'shh')
})
await test('a failing welcome email never blocks a sign-up', async () => {
  await db.exec('drop function net.http_post')
  await db.query('insert into auth.users values ($1, $2, now())', ['eeeeeeee-0000-4000-8000-000000000005', 'e@example.com'])
})
console.log(`${count} checks passed`)
