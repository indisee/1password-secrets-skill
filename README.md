# 1password-secrets: a Claude Code skill

This skill teaches Claude Code to keep secrets in 1Password. A repo holds only
`op://` references, usually in a committed `.env.tpl`, and they are resolved at
run time with `op run` / `op inject`. Plaintext `.env` files go away.

What it covers:
- the `.env.tpl` + `op run` / `op inject` pattern, including how to pass secrets
  to VMs and remote hosts over stdin
- migrating repos off plaintext `.env` files
- which values are not secrets (key IDs, team IDs, client IDs) and stay in the repo
- keys that are files (`.p8`, `.p12`, service-account JSON): default location,
  a copy in 1Password, revoking one that was committed
- plaintext `export KEY=…` in `~/.zshrc`: a per-command `op run` wrapper instead
  of `op read` in the profile
- what the desktop app's "get CLI access" prompt really grants (the whole
  account), and a read-only service account scoped to one vault for scripts and
  agents, with its token kept in the macOS Keychain
- checking secrets without printing them (`scripts/check-refs.sh`)
- listing `.env` files across repos, names only (`scripts/env-inventory.sh`)
- fixing "1Password CLI couldn't connect to the 1Password desktop app"

## Install

```bash
git clone https://github.com/indisee/1password-secrets-skill ~/.claude/skills/1password-secrets
```

To update:

```bash
git -C ~/.claude/skills/1password-secrets pull
```

Requirements: the 1Password app with Settings → Developer → "Integrate with
1Password CLI" turned on, and the CLI: `brew install --cask 1password-cli`.

## Scripts

```bash
scripts/check-refs.sh .env.tpl [.env]   # resolve each reference; print length + 4-char prefix, compare with a plain file
scripts/env-inventory.sh ~/Dev          # every .env* file: variable names, plaintext vs op-ref, git status
```

Neither script prints secret values.
