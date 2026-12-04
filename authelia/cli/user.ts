#!/usr/bin/env bun
// A person who may use forgejo-mcp: their Authelia login, and the Forgejo Authorized
// Integration that lets forgejo-mcp act as them. Run on the Pi, in the authelia folder, once per
// person: `make user`, then `make integration` once forgejo-mcp is up.
//
// usage:
//   op read op://<vault>/<item>/password | bun cli/user.ts login <username> <email>
//       add the user to users.yml, the password from stdin
//   bun cli/user.ts integration <username>
//       create their integration in Forgejo, write its audience into users.yml as forgejo_aud
//
// Two steps because of the order things start in: Authelia needs the user to exist,
// forgejo-mcp needs Authelia to answer, and Forgejo refuses an integration whose issuer
// (forgejo-mcp) does not answer yet.
//
// The integration's rule `sub = <the user's Authelia subject>` ties the two: without it,
// anyone whose token carried this audience would act as this user. The subject is pinned
// in Authelia's database before the first login, so the rule can name it.
//
// Both steps are idempotent. A user already in users.yml is left alone. An integration
// converges on SCOPES: one that already has them is left alone; one that differs is made
// again (Forgejo's CLI can create an integration but not edit or delete one), which mints
// a new audience, so forgejo_aud is rewritten. The old one stops being issued and is
// deleted by hand, in Forgejo under Settings, Applications; the command prints which.
import { $ } from 'bun'
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { dirname } from 'node:path'

const usersFile = process.env.USERS_FILE ?? 'users/users.yml'
const scopes = (
  process.env.SCOPES ?? 'read:user,write:repository,write:issue,read:organization'
).split(',')

const commands: Record<string, (args: string[]) => Promise<void>> = {
  login,
  integration,
}
const [command = '', ...args] = process.argv.slice(2)
const run = commands[command]
if (!run) {
  const usage =
    readFileSync(import.meta.path, 'utf8').match(/^\/\/ usage:[\s\S]*?(?=^(?!\/\/))/m)?.[0] ?? ''
  process.stderr.write(usage.replace(/^\/\/ ?/gm, ''))
  process.exit(2)
}
try {
  await run(args)
} catch (e) {
  console.error((e as Error).message)
  process.exit(1)
}

async function login([user, email]: string[]) {
  if (!user || !email) {
    throw new Error('usage: cli/user.ts login <username> <email>')
  }
  const users = readUsers()
  if (users[user]) {
    return console.log(`${user} is in ${usersFile}`)
  }

  // As `$(cat)` would: a password piped from `op read` ends in a newline that is not its.
  const password = (await Bun.stdin.text()).replace(/\n+$/, '')
  if (!password) {
    throw new Error('no password on stdin')
  }
  users[user] = {
    displayname: user,
    email,
    password: await hash(password),
    extra: { forgejo_aud: '' },
  }
  writeUsers(users)
  console.log(`added ${user}`)
}

type User = {
  displayname: string
  email: string
  password: string
  extra?: { forgejo_aud?: string }
}

/** Authelia's own argon2id time cost; Bun's defaults are otherwise the same. In process,
 *  so the password never reaches a command line `ps` could read. */
function hash(password: string) {
  return Bun.password.hash(password, { algorithm: 'argon2id', timeCost: 3 })
}

async function integration([user]: string[]) {
  if (!user) {
    throw new Error('usage: cli/user.ts integration <username>')
  }
  const host = process.env.FORGEJO_MCP_HOST
  if (!host) {
    throw new Error('set FORGEJO_MCP_HOST, see .env.example')
  }
  const users = readUsers()
  const entry = users[user]
  if (!entry) {
    throw new Error(`${user} is not in ${usersFile} — run login first`)
  }
  const previous = entry.extra?.forgejo_aud
  if (previous) {
    const have = await scopesOf(previous)
    if (have && sameScopes(have, scopes)) {
      return console.log(`${user} has a forgejo_aud with the wanted scopes`)
    }
  }

  const sub = await subject(user)
  const flags = [
    ['--username', user],
    ['--name', 'forgejo-mcp'],
    ['--issuer', `https://${host}/issuer`],
    ['--claim-eq', `sub=${sub}`],
    ...scopes.map(scope => ['--scope', scope]),
  ].flat()
  const result =
    await $`docker exec -u git forgejo forgejo admin user create-authorized-integration ${flags}`
      .nothrow()
      .quiet()
  const out = `${result.stdout}${result.stderr}`
  if (result.exitCode !== 0) {
    throw new Error(out)
  }

  const audience = audienceIn(result.stdout.toString())
  if (!audience) {
    throw new Error(`no audience in Forgejo's answer — did its output change?\n${out}`)
  }
  entry.extra = {
    ...entry.extra,
    forgejo_aud: audience,
  }
  writeUsers(users)
  console.log(`${user}: integration created, forgejo_aud written (sub ${sub})`)
  if (previous) {
    console.log(
      `its scopes differed, so the integration with audience ${previous} is no longer used: ` +
        'delete it in Forgejo, Settings, Applications'
    )
  }
}

/** The scopes Forgejo stored for an audience, or undefined when it has no such integration.
 *  Read straight from its database: the CLI has no list command. */
async function scopesOf(audience: string) {
  if (!/^[\w:.-]+$/.test(audience)) {
    throw new Error(`forgejo_aud looks wrong: ${audience}`)
  }
  const query = `select scope from authorized_integration where audience = '${audience}'`
  const result = await $`docker exec forgejo sqlite3 /data/gitea/gitea.db ${query}`
    .nothrow()
    .quiet()
  if (result.exitCode !== 0) {
    throw new Error(`${result.stdout}${result.stderr}`)
  }
  const stored = result.stdout.toString().trim()
  return stored ? stored.split(',') : undefined
}

function sameScopes(a: string[], b: string[]) {
  const sorted = (list: string[]) => [...new Set(list)].sort().join(',')
  return sorted(a) === sorted(b)
}

/** The user's opaque subject, the `sub` of their tokens. Pinned now if they have none yet,
 *  so it is known before the first login. */
async function subject(user: string) {
  const pinned = await subjectOf(user)
  if (pinned) {
    return pinned
  }
  await $`docker exec authelia authelia storage user identifiers add ${user}`.quiet()

  const added = await subjectOf(user)
  if (!added) {
    throw new Error(`no openid subject for ${user} in Authelia's database`)
  }
  return added
}

async function subjectOf(user: string) {
  const exportIds = [
    'authelia storage user identifiers export --file /tmp/ids.yml >/dev/null',
    'cat /tmp/ids.yml',
    'rm /tmp/ids.yml',
  ].join(' && ')
  const result = await $`docker exec authelia sh -c ${exportIds}`.nothrow().quiet()
  if (result.exitCode !== 0) {
    const out = `${result.stdout}${result.stderr}`
    // An empty table is refused, not exported: nobody has a subject yet.
    if (out.includes('no data to export')) {
      return undefined
    }
    throw new Error(out)
  }
  const out = result.stdout.toString()

  type Identifier = { username: string; service: string; identifier: string }
  const parsed = Bun.YAML.parse(out) as { identifiers?: Identifier[] } | null
  const ids = parsed?.identifiers ?? []
  return ids.find(id => id.username === user && id.service === 'openid')?.identifier
}

/** forgejo admin user create-authorized-integration prints indented JSON. */
function audienceIn(out: string): string | undefined {
  try {
    const answer = JSON.parse(out) as { audience?: string }
    return answer.audience || undefined
  } catch {
    return undefined
  }
}

function readUsers(): Record<string, User> {
  if (!existsSync(usersFile)) {
    return {}
  }
  const parsed = Bun.YAML.parse(readFileSync(usersFile, 'utf8')) as {
    users?: Record<string, User>
  } | null
  return parsed?.users ?? {}
}

/** Authelia watches the folder and reloads on its own. 0700 and 0600 when created: the
 *  file holds password hashes. */
function writeUsers(users: Record<string, User>) {
  mkdirSync(dirname(usersFile), { recursive: true, mode: 0o700 })
  writeFileSync(usersFile, Bun.YAML.stringify({ users }, null, 2), { mode: 0o600 })
}
