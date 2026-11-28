---
name: 1password-secrets
description: Keep API keys, tokens and passwords in 1Password and reference them from repos with op:// secret references (.env.tpl + op inject / op run) instead of plaintext .env files. Use this whenever a project needs a secret (API key, OAuth token, DB password) to run, when the user mentions .env files, scattered keys, rotating a key, 1Password, the op CLI, op inject, op run or op:// references, when secrets must be passed to a VM, container or remote host, when keys are exported in a shell profile (.zshrc), when a key is a file (.p8, .p12, service-account JSON) or an App Store Connect / signing key, when deciding whether an ID belongs in the repo, or when a script or agent needs secrets without Touch ID prompts (service accounts, OP_SERVICE_ACCOUNT_TOKEN), when the user asks what the "Allow ... to get CLI access" prompt grants, or when op fails with "couldn't connect to the 1Password desktop app" — even if the user doesn't name 1Password.
---

# Secrets via 1Password CLI

The user keeps secrets in 1Password. Repos hold only *references* to them, so a
key lives in exactly one place, rotating it is one edit, and nothing secret is
ever committed.

## Ground rules (why they matter)

- **Never print a secret value**, not in a reply, a log line, or command output
  you read. Output you see may be stored in transcripts. To prove a value
  resolved, show only the variable name and a short prefix, or compare it with
  `cmp` (see "Verifying without revealing").
- **The user puts secret values into 1Password themselves.** Tell them which item
  to create (vault, item name, type, field), but don't move values around with
  `op item create` from files or paste them yourself: it routes the secret
  through your context.
- **Delete an old plaintext `.env` only after** the reference resolves and matches,
  and only after the user says yes. It's their only other copy.
- Secrets travel over **stdin or pipes**, never as command-line arguments (those
  show up in `ps`, shell history and logs) and never via temp files on the host.

## The pattern

`.env.tpl` (committed, contains no secrets):
```
# 1Password secret references only, resolved at run time.
CLAUDE_CODE_OAUTH_TOKEN=op://API/claude-code-oauth/credential
DATABASE_URL=op://API/myapp-postgres/connection string
```
Reference format: `op://<vault>/<item>/<field>`. Spaces are fine, no quoting needed.
Keep secrets that scripts and agents use in a dedicated vault (here `API`), not
in `Private`: a service account (below) can never be given the Private vault.
For an "API Credential" item the field is `credential`. For a "Login" item it's
`username` / `password`.

`.gitignore` keeps any resolved file out: `.env`, `.env.local`, `*.env`.

Use it at run time, in order of preference:

| Need | Command |
|---|---|
| Run a process with secrets in its env | `op run --env-file .env.tpl -- npm start` |
| Feed secrets to something that reads env text | `op inject -i .env.tpl \| <consumer>` |
| One value in a script | `TOKEN="$(op read 'op://Vault/item/field')"` |
| Send to a VM / remote host | `op inject -i .env.tpl \| ssh host 'umask 077; cat > ~/.app-env'` |

`op run` also masks the secret values if the child process prints them.

### Pitfall: `op://` inside comments

`op inject` scans the **whole file**, comments included. A comment such as
`# op:// references only` fails with `invalid secret reference ... too few '/'`.
Don't write the literal `op://` anywhere in a template except in real references.

## Who can read what: desktop app vs service account

**Desktop app integration** (the "Allow <app> to get CLI access" prompt) is not
scoped to the item being read. One Touch ID approval gives that terminal session
**full access to every vault in the account** until 10 minutes pass without an
`op` call or 1Password locks. Say so if the user asks what the prompt grants. While
it is open, run only the `op` commands the task needs (no `op vault list` or
`op item list` across vaults out of curiosity). It also expires mid-run: a
command that waits on the prompt gives up after about a minute with
`authorization timeout` or `account is not signed in`.

**Service account**: for scripts and agents, the better default. Read-only access
to chosen vaults, no Touch ID, no desktop app. Facts that matter:
- Created on 1Password.com (Developer → Directory → Other under Infrastructure
  Secrets Management → Create a Service Account) or with the CLI. Not in the
  desktop app's settings. If neither offers it, an account admin has to grant the
  permission to create service accounts.
- Built-in Private/Personal/Employee vaults can't be granted. Move the items to a
  dedicated vault first (the user does that in the app).
- Vault access and permissions are fixed at creation; to change them, create a new one.
- The token (`ops_…`) is shown once and is itself a secret. Store it in the
  macOS Keychain, not in a file or shell profile.

The user runs creation in their own terminal, so the token never passes through
your context. It goes straight into the Keychain:
```bash
security add-generic-password -U -a "$USER" -s op-agent-vm -w "$(op service-account create agent-vm --vault API:read_items --raw)"
```
(`--expires-in 90d` limits its life. The token is briefly visible in `ps` while
`security` runs, which is acceptable on a single-user Mac.) The user checks it with
`security find-generic-password -s op-agent-vm -w | cut -c1-4`, which should print `ops_`.

Use it per command, never exported globally:
```bash
sa="$(security find-generic-password -s op-agent-vm -w 2>/dev/null)" || sa=""
OP_SERVICE_ACCOUNT_TOKEN="$sa" op inject -i .env.tpl | <consumer>
```
An empty `OP_SERVICE_ACCOUNT_TOKEN` makes `op` fall back to the desktop app, so
the same line works on a machine without the Keychain item. Verify the scope
without printing the token: `op whoami` shows `User Type: SERVICE_ACCOUNT`,
`op vault list` lists only the granted vaults, and reading from another vault
fails with `"<vault>" isn't a vault in this account`.

## Not everything is a secret

A value is secret only if it grants access on its own. Identifiers that are
useless without a private key or password (App Store Connect Key ID and Issuer
ID, Apple Team ID, OAuth client IDs, bundle IDs, project IDs) belong in the
repo, in a small committed config the scripts read, with an env var of the same
name allowed to override. Then a new machine needs only the secret itself, and
1Password holds only what actually needs protecting. When in doubt, ask: "can
someone do anything with this value alone?"

## Keys that are files (.p8, .p12, service-account JSON)

Some tools want a **path** to a key file, not a value in an env var (App Store
Connect `.p8`, signing `.p12`, Google service-account JSON). Resolving such a key
from 1Password at run time means writing it to a temp file, which the ground
rules forbid. So:

- Keep the file where the tool looks for it by default, outside any repo, mode
  `600` (App Store Connect: `~/.appstoreconnect/private_keys/AuthKey_<KeyID>.p8`).
  Scripts derive the path from the committed identifiers instead of needing a
  `*_KEY_PATH` variable; an env var may override it.
- The user keeps a copy in 1Password as a **Document** (with the identifiers as
  fields next to it), for a new machine and for rotation. Restoring is the user's
  step: `op document get <item> --out-file <path>` and `chmod 600`.
- `.gitignore` gets the extension (`*.p8`, `*.p12`). A key file found already
  committed is in history and on the remote: deleting it fixes nothing, the key
  has to be revoked and replaced by the user in the issuing console.

## Shell profiles: no `op read` in `.zshrc`

A plaintext `export SOME_KEY=…` in `~/.zshrc` is a migration target like a
`.env`. Don't replace it with `export SOME_KEY="$(op read …)"`: every new shell,
including each command an agent runs, then asks for Touch ID or hangs. Give the
key only to the command that needs it, with a small function:

```bash
# <service> key from 1Password, only for the command that needs it: withfoo <command>
withfoo() {
  local sa; sa="$(security find-generic-password -s op-agent-vm -w 2>/dev/null)" || sa=""
  OP_SERVICE_ACCOUNT_TOKEN="$sa" FOO_KEY='op://API/foo-api/credential' op run -- "$@"
}
```

`op run` resolves any env var whose value is a secret reference, so no template
file is needed. With the service account token from the Keychain (see "Who can
read what") it needs no Touch ID and reads only the granted vault; without the
Keychain item it falls back to the desktop app. Before removing the plaintext line: check that nothing reads the
variable without the wrapper (grep the user's repos and tools), compare the
values (`[ "$(op read …)" = "$SOME_KEY" ] && echo match`, never printing either),
and ask. Afterwards, verify in a fresh shell with `env -u SOME_KEY zsh -ic …`: a
plain `zsh -ic` inherits the old value from the parent process. Don't copy the
profile to a backup file: it holds the plaintext key.

## Migrating a repo off plaintext .env

1. Inventory without values: `scripts/env-inventory.sh ~/Dev` lists every `.env*`
   file with variable **names** only, and flags names that repeat across repos
   (good candidates for one shared 1Password item).
2. Agree on vault and item names with the user. Suggest one item per service
   (`github-pat`, `openai-api`), not one per repo.
3. The user creates the items in 1Password.
4. Write `.env.tpl` with references. Make sure `.env` is in `.gitignore`.
5. Point the project's scripts at `op run` / `op inject` (keep a fallback to plain
   `.env` only if the user wants one, and print a warning when it's used).
6. Verify: `scripts/check-refs.sh .env.tpl [.env]`.
7. Ask, then delete the plaintext `.env`. Check `git log --all -- .env`: if it was
   ever committed, the secret is in history and should be rotated.

## Verifying without revealing

`scripts/check-refs.sh <template> [plain-env]` resolves each reference and prints
`NAME: ok (N chars, prefix ab…)`. If a plain env file is given, it also reports
whether each value matches it. It never prints full values.

Manual equivalents:
```bash
op inject -i .env.tpl | cut -c1-30                                  # name + short prefix
cmp -s <(op inject -i .env.tpl | grep '^KEY=') <(grep '^KEY=' .env) && echo same
```

## Troubleshooting

**`1Password CLI couldn't connect to the 1Password desktop app`**. Check in this
order (the error text always says "update the app", which is often not the cause):
1. 1Password → Settings → Developer → **Integrate with 1Password CLI** is on.
   You can read it without opening the app:
   `developers.cliSharedLockState.enabled` in
   `~/Library/Group Containers/2BUA8C4S2C.com.1password/Library/Application Support/1Password/Data/settings/settings.json`
   (read only that key, the file has other settings).
2. **macOS is blocking 1Password's background activity**: System Settings →
   General → Login Items & Extensions → allow 1Password in background. This was
   the real cause once, after the integration was already on and the app restarted.
3. Quit the app fully (⌘Q) and reopen.
4. Update the app (1Password → Check for Updates) if the CLI is much newer.

`op whoami --debug` shows where the connection fails. When the connection works,
the first call blocks on a Touch ID / authorize prompt: tell the user to look for
it rather than treating the hang as a failure. If those prompts keep getting in the
way of a script or agent, suggest a service account (see above).

**`op` works in the user's terminal but not in Claude's shell** (or the other way
around): run the check in both before concluding anything. A sandbox can block
the app's socket, but don't assume it is the sandbox.

**Install**: `brew install --cask 1password-cli` (binary `op`).
