# CLI reference (`botwrangler`)

The `botwrangler` command runs and manages Botwrangler servers, background services, remote access, threads, workflows, and diagnostics. Run `botwrangler --help` or `botwrangler <command> --help` for full flags.

See [Install Botwrangler](./install.md#command-line) for installation (`curl -fsSL https://raw.githubusercontent.com/benbrackenbury/botwrangler/main/scripts/install.sh | sh`, `irm https://raw.githubusercontent.com/benbrackenbury/botwrangler/main/scripts/install.ps1 | iex`, or `npx botwrangler@latest`).

## Running and connecting

| Command                  | Description                                                                                                                      |
| ------------------------ | -------------------------------------------------------------------------------------------------------------------------------- |
| `botwrangler [path]` / `botwrangler start` | Start a foreground server and open the web app (optionally in a project directory).                                              |
| `botwrangler serve`               | Start the server without opening a browser (`--lan`, `--tailscale-serve`, `--host`, `--port`, `--base-dir`).                     |
| `botwrangler app [path]`          | Open a directory as a project/thread in the running desktop app.                                                                 |
| `botwrangler up`                  | Interactive setup for remote access (T3 Connect and/or LAN) plus background service (`--connect`, `--lan`, `--no-lan`, `--yes`). |
| `botwrangler connect`             | Manage T3 Connect (`botwrangler connect`, `--for <email>`, `request`, `status`, `login`, `logout`, `link`, `unlink`).                     |
| `botwrangler status`              | Show how other devices can reach this host (`--json`).                                                                           |
| `botwrangler pair`                | Generate a one-time pairing URL / QR code (`--tailscale`, `--scope <scope>`).                                                    |

## Background service and updates

| Command                       | Description                                                                                                                                         |
| ----------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------- |
| `botwrangler service`                  | Manage the background service (`install`, `status`, `restart`, `uninstall`, `protect [--undo]`). See [Background service](./background-service.md). |
| `botwrangler update [version]`         | Update `botwrangler` and the service (`--channel nightly`, `--allow-downgrade`, `--yes`).                                                                    |
| `botwrangler install` / `botwrangler uninstall` | Install or remove the `botwrangler` launcher and background service (keeps `~/.botwrangler/userdata`).                                                                |

## Threads, projects, and workflows

| Command       | Description                                                                                                                                                                                                   |
| ------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `botwrangler thread`   | Script threads on the host (`start`, `send`, `show`, `list`; supports `--wait`, `--json`, `--worktree`, `--provider`, `--model`, `--option`). See [Host scripts](./outside-agents.md#host-scripts-t3-thread). |
| `botwrangler project`  | Manage projects on the host (e.g. `botwrangler project add <path> --track <folder>`).                                                                                                                                  |
| `botwrangler workflow` | Start and steer durable workflows (`start`, `list`, `show`, `resume`, `cancel`, `questions`, `signal`, `withdraw`, `hooks`, `store`). See [Workflows](./workflows.md).                                        |

## Environments, auth, themes, and policy

| Command          | Description                                                                                                                                                                           |
| ---------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `botwrangler environment` | Name this environment on every device (`botwrangler environment name "Big Box"`, `--reset`), or link peer environments (`link <addr> --pairing-code <code> --access <mode>`, `--from <file>`). |
| `botwrangler auth`        | Manage pairing codes, sessions, and T3 Connect device approvals (`pairing create`, `session list/revoke/issue`, `connect-device list/approve/revoke`).                                |
| `botwrangler theme`       | Manage server-published themes (`set <id>`, `clear`, `show`). See [Appearance](./appearance.md#environment-themes).                                                                   |
| `botwrangler policy`      | Validate, inspect, and generate MDM/GPO templates for [managed policies](./managed-policy.md) (`check`, `show`, `settings`, `templates`).                                             |

## Diagnostics and maintenance

| Command            | Description                                                                                                |
| ------------------ | ---------------------------------------------------------------------------------------------------------- |
| `botwrangler doctor`        | Inspect database size and reclaim disk space (`--dry-run`, `--fix`).                                       |
| `botwrangler browser setup` | One-time Linux host setup (AppArmor sandbox profile, libraries, fonts) for the headless preview browser.   |
| `botwrangler trace summary` | Summarize local server trace latency and errors (`--since 30m`, `--limit 50`).                             |
| `botwrangler triage`        | Launch Claude Code, Codex, or Antigravity in your terminal with the T3 triage playbook.                    |
| `botwrangler feedback`      | Send or inspect agent feedback reports (`list [--json]`, `--kind`, `--subject`, `--expected`, `--actual`). |
