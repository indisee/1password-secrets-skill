---
name: 1password-secrets
description: Keep API keys, tokens and passwords in 1Password and reference them from repos with op:// secret references (.env.tpl + op inject / op run) instead of plaintext .env files. Use this whenever a project needs a secret (API key, OAuth token, DB password) to run, when the user mentions .env files, scattered keys, rotating a key, 1Password, the op CLI, op inject, op run or op:// references, when secrets must be passed to a VM, container or remote host, or when op fails with "couldn't connect to the 1Password desktop app" — even if the user doesn't name 1Password.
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
CLAUDE_CODE_OAUTH_TOKEN=op://Private/claude-code-oauth/credential
DATABASE_URL=op://Dev/myapp-postgres/connection string
```
Reference format: `op://<vault>/<item>/<field>`. Spaces are fine, no quoting needed.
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
it rather than treating the hang as a failure.

**`op` works in the user's terminal but not in Claude's shell** (or the other way
around): run the check in both before concluding anything. A sandbox can block
the app's socket, but don't assume it is the sandbox.

**Install**: `brew install --cask 1password-cli` (binary `op`).
