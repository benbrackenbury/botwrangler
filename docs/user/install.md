# Install Botwrangler

Botwrangler runs coding agents on your computer (or server) and lets you control them from the desktop app, web app, or mobile app. Install Botwrangler on the machine where your agents will run first.

## Requirements

You need at least one installed, authenticated coding agent (provider) before starting a thread. You can launch Botwrangler first and set up providers from the [Welcome page](./welcome-page.md) or **Settings → Providers**.

## Command line

Install the `botwrangler` command to `~/.local/bin`:

```bash
# macOS / Linux
curl -fsSL https://raw.githubusercontent.com/benbrackenbury/botwrangler/main/scripts/install.sh | sh
```

```powershell
# Windows (PowerShell)
irm https://raw.githubusercontent.com/benbrackenbury/botwrangler/main/scripts/install.ps1 | iex
```

Set `BOTWRANGLER_CHANNEL=nightly` for nightly builds or `BOTWRANGLER_VERSION=<ver>` to pin a version. To try once without installing, run `npx botwrangler@latest` (requires Node.js; always runs the latest stable release).

| Task                          | Command                                                                 |
| ----------------------------- | ----------------------------------------------------------------------- |
| Start server and open web app | `botwrangler` (or `botwrangler ./my-project`)                                    |
| Start server without browser  | `botwrangler serve`                                                              |
| Set up remote access          | `botwrangler up` ([Remote access](./remote-access.md))                           |
| Run in the background         | `botwrangler service install` ([Background service](./background-service.md))    |
| Update                        | `botwrangler update`                                                             |
| Reclaim database space        | `botwrangler doctor` ([Details](./background-service.md#reclaim-database-space)) |
| Uninstall                     | `botwrangler uninstall`                                                          |

If `botwrangler` reports a server is already running, connect with `botwrangler pair` or pass a separate `--base-dir`. Run `botwrangler --help` for all commands.

### Intel Macs

There is no standalone `botwrangler` binary for Intel Macs—use the desktop app, or build a server from source with `vp` ([development runbook](https://github.com/pingdotgg/t3code/blob/main/docs/operations/00_development.md#first-checkout)):

```bash
git clone https://github.com/pingdotgg/t3code
cd t3code && vp i && vp run build:desktop
node apps/server/dist/bin.mjs
```

## Desktop app

Download from [GitHub Releases](https://github.com/pingdotgg/t3code/releases) or install via a package manager:

| Platform                | Command                                                          |
| ----------------------- | ---------------------------------------------------------------- |
| macOS                   | `brew install --cask t3-code`                                    |
| Windows                 | `winget install T3Tools.T3Code` or `scoop install extras/t3code` |
| Debian / Ubuntu         | `sudo apt install ./Botwrangler-*.deb`                               |
| Arch Linux              | `yay -S t3code-bin` (or `yay -S t3code-nightly-bin`)             |
| Nix (flakes, Nix 2.30+) | `nix profile add github:NixOS/nixpkgs/nixos-unstable#t3code`     |

- **Linux AppImage**: `chmod +x ./Botwrangler-*.AppImage && ./Botwrangler-*.AppImage` (x86_64 and ARM64). `.deb` self-updates with a password prompt; update AUR packages via your AUR helper (`yay -Syu`).
- **NixOS / Home Manager**: Add `pkgs.t3code` to `environment.systemPackages` or `home.packages` (`t3code-desktop` launches the app; `botwrangler` is included). Update via Nix rather than the in-app updater.

### The `botwrangler` command

The desktop app bundles `botwrangler` and sets it up on first launch (manage anytime under **Settings → About → botwrangler command**). Use **Add to PATH** if needed, then open a new terminal.

- **Open a folder in the running desktop app**: Run `botwrangler app` (or `botwrangler app ../my-project`) from a terminal, or drag folders from your file manager onto the desktop sidebar.

### Windows Subsystem for Linux

Select a WSL distro in **Settings → Sharing & access** to run agents and projects inside WSL (install provider CLIs inside that distro). Botwrangler manages its own server runtime inside WSL automatically.

## Mobile app

Install from the [App Store](https://apps.apple.com/us/app/t3-code-remote-claude-more/id6787819824) or [Google Play](https://play.google.com/store/apps/details?id=com.t3tools.t3code) (QR codes are also in **Settings → About → Mobile app**). The mobile app connects to a server on another machine via [remote access](./remote-access.md).

- Store builds work with both Stable and Nightly servers. Optional Android beta APKs are under [Android beta releases](https://github.com/pingdotgg/t3code/releases?q=android-beta-).
- If the published React Native iOS build crashes on launch, open **Settings → Diagnostics** on the next launch to copy recent startup crash reports.
- To run the native UIKit iOS client from this repo, open [`apps/ios/Botwrangler.xcodeproj`](../../apps/ios/README.md) in Xcode. Android from source is still [`apps/mobile`](../../apps/mobile/README.md).

## Providers

Open **Settings → Providers** (web or desktop), select the environment, and enable the providers you use. Installation and sign-in always happen on the **environment's machine**.

| Provider         | Install and authenticate                                                                                                                | Guide                                     |
| ---------------- | --------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------- |
| **Codex**        | **Set up** on the Welcome page installs [Codex CLI](https://developers.openai.com/codex/cli) and signs in, or run `codex login`.        | [Codex](./providers-codex.md)             |
| **Claude**       | **Set up** on the Welcome page installs [Claude Code](https://claude.com/product/claude-code) and signs in, or run `claude auth login`. | [Claude](./providers-claude.md)           |
| **Grok Build**   | Enable Grok Build and sign in in Settings, or set `CURSOR_API_KEY`.                                                                     | [Grok Build](./providers-grok.md)         |
| **Antigravity**  | **Set up** on the Welcome page installs Google's CLI (or the managed runtime) and signs in with Google.                                 | [Antigravity](./providers-antigravity.md) |
| **OpenCode**     | Install [OpenCode](https://opencode.ai) and run `opencode auth login`.                                                                  | [OpenCode](./providers-opencode.md)       |
| **Kiro**         | Install [Kiro CLI](https://kiro.dev/docs/cli/) and run `kiro-cli login`.                                                                | [Kiro](./providers-kiro.md)               |
| **Pi**           | Install [Pi](./providers-pi.md) (Node.js 22.19+) and run `pi` → `/login`.                                                               | [Pi](./providers-pi.md)                   |
| **Muse Code**    | Install [Muse Code](https://dev.meta.ai/docs/muse-code) and run `muse login`.                                                           | [Muse Code](./providers-muse.md)          |
| **fx**           | Install [fx](https://fx.sh) and run `fx login`.                                                                                         | [fx](./providers-fx.md)                   |
| **ACP Registry** | Add GitHub Copilot and other agents in **Settings → Providers → Add provider → Show more**.                                             | [ACP](./providers-acp.md)                 |

- **Binary path**: If a CLI isn't on the server's `PATH` (common with version managers), set **Binary path** in the provider's settings.
- **Updates**: Click **Update now** on outdated provider cards (supports Homebrew, mise `latest`, npm/pnpm/Yarn/Bun/Volta/Vite+, or the CLI's own updater; update Nix, Chocolatey, or pinned mise installs manually).
- **Multiple instances**: Add extra provider instances for separate accounts, API keys, or custom endpoints (mark secret env vars as sensitive).

### Provider check timeouts

If a working CLI times out during Botwrangler's readiness check, increase its probe deadline (in milliseconds) in the server's environment (or systemd override / `service.env`) and restart:

```bash
BOTWRANGLER_CODEX_PROBE_TIMEOUT_MS=60000 BOTWRANGLER_CLAUDE_PROBE_TIMEOUT_MS=60000 botwrangler serve
```

| Provider     | Environment variable                   |
| ------------ | -------------------------------------- |
| Codex        | `BOTWRANGLER_CODEX_PROBE_TIMEOUT_MS`        |
| Claude       | `BOTWRANGLER_CLAUDE_PROBE_TIMEOUT_MS`       |
| Grok Build   | `BOTWRANGLER_CURSOR_PROBE_TIMEOUT_MS`       |
| Antigravity  | `BOTWRANGLER_ANTIGRAVITY_PROBE_TIMEOUT_MS`  |
| Kiro         | `BOTWRANGLER_KIRO_PROBE_TIMEOUT_MS`         |
| fx           | `BOTWRANGLER_FX_PROBE_TIMEOUT_MS`           |
| Pi           | `BOTWRANGLER_PI_PROBE_TIMEOUT_MS`           |
| Muse Code    | `BOTWRANGLER_MUSE_PROBE_TIMEOUT_MS`         |
| OpenCode     | `BOTWRANGLER_OPENCODE_PROBE_TIMEOUT_MS`     |
| ACP Registry | `BOTWRANGLER_ACP_REGISTRY_PROBE_TIMEOUT_MS` |

## Next steps

- [User guide index](./README.md): overview of how Botwrangler works.
- [Working with threads](./thread-sidebar.md): start tasks and organize parallel work.
- [Permission modes](./permission-modes.md): control when agents ask before acting.
- [Remote access](./remote-access.md): connect from another device.
- [Updating Botwrangler](./updating.md): keep apps, servers, and providers up to date.
