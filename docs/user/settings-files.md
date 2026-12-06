# Settings files

Every Settings control has a matching key in a file on disk. Edit the file or the Settings UI; Botwrangler keeps them in sync and rereads a file as soon as you save it.

## Where the files live

Under `<t3-home>/userdata` (`~/.t3/userdata` by default):

| File                                               | What it stores                                                                     |
| -------------------------------------------------- | ---------------------------------------------------------------------------------- |
| `settings.json` or `settings.toml`                 | This environment: providers, MCP servers, threads, worktrees, source control, labs |
| `client-settings.json` or `client-settings.toml`   | This device: appearance, confirmations, sidebar, browser, SnapShot                 |
| `desktop-settings.json` or `desktop-settings.toml` | Desktop shell: window size, update channel, LAN exposure, WSL                      |

JSON is the default. If the `.json` file is missing, Botwrangler reads the `.toml` file next to it. When both exist, JSON wins. Saving from Settings writes the format that's already there.

TOML cannot store JSON `null`. Use `nulls = ["sidebarAutoSettleAfterDays"]` for a key that must be null, or `reset = ["defaultModelSelection"]` to drop a value inherited from an included file so the built-in default applies.

## Split global and machine-local files

Point a local file at another with `include`. Paths can be absolute, relative to the file, or `~/…`. Several files overlay in order; later files win. Settings writes only the local file, as the difference from what the included files already set.

Machine-local environment name, shared MCP servers in a Botwrangler folder in your dotfiles. Data still lives in `~/.t3`:

```toml
# ~/.t3/userdata/settings.toml
include = "~/dotfiles/botwrangler/settings.toml"
environmentName = "Office"
```

```toml
# ~/dotfiles/botwrangler/settings.toml
workflowsEnabled = true

[mcpServers.playwright]
command = "npx"
args = ["@playwright/mcp@latest"]
```

The same `include` works in `client-settings.toml` and `desktop-settings.toml`. Window position stays in the local desktop file even when appearance lives in a shared client file.

A missing include is skipped (the rest of the file still loads). A file Botwrangler can't parse keeps the previous settings until you fix it; the server log names the problem.

Secrets still never go in these files. See [MCP servers and skills](./tools.md) and [Secrets](./secrets.md).
