# TimeToCraft: Forever

Standalone, zero-dependency crafting timer addon for **World of Warcraft: Forever** (`## Interface: 16001`) that previews total batch craft time and shows live batch countdown bars.

## Features

| Feature | Behavior |
| :--- | :--- |
| **Craft Time Previews** | Displays total estimated craft time for the selected recipe and quantity in Professions, TradeSkill, and Craft windows. |
| **Live Batch Progress** | Tracks total batch completion and per-item cast progress with a dual-layer status bar and countdown timer. |
| **Floating Cast Replacement** | Shows a floating batch progress bar over the default Blizzard cast bar during active crafts. |
| **Learned Cast Times** | Caches observed recipe cast durations in `TimeToCraftDB` across sessions when spell metadata is unavailable. |

## Installation (WoW: Forever)

### Manual Install (Windows / macOS / Linux)
1. Download the release archive or clone this repository.
2. Copy the folder into your WoW: Forever `AddOns` directory as **`TimeToCraft`** (casing must match `TimeToCraft.toc`):

| Platform | Target Path |
| :--- | :--- |
| **Windows** | `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\TimeToCraft` |
| **macOS** | `/Applications/World of Warcraft/_forever_/Interface/AddOns/TimeToCraft` |
| **Linux (Lutris / Wine)** | `~/Games/battlenet/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns/TimeToCraft` |

3. Verify `TimeToCraft.toc` sits at `AddOns/TimeToCraft/TimeToCraft.toc`.
4. Launch WoW: Forever (or run `/reload`) and enable **TimeToCraft**.

### Developer Symlink (Linux / macOS)
Run from the repository root:

```bash
./scripts/install-local.sh
# Or specify a custom AddOns directory:
./scripts/install-local.sh "/path/to/_forever_/Interface/AddOns"
```

## Slash Commands

| Command | Action |
| :--- | :--- |
| `/ttc` or `/timetocraft` | Print active UI hook status and count of learned recipe cast times. |
| `/ttc reset` | Clear all cached recipe cast times from `TimeToCraftDB`. |

## Development & Linting

Static analysis runs in Docker with **Lua 5.1** and **`luacheck`**:

```bash
docker build -t time-to-craft-test .
./scripts/lint.sh
```

## Releasing to CurseForge (GitHub Actions)

Releases run via [.github/workflows/release.yml](.github/workflows/release.yml) using `BigWigsMods/packager@v2` and [.pkgmeta](.pkgmeta).

1. Create the **TimeToCraft: Forever** project on CurseForge (MIT license, WoW: Forever / `16001`) and copy its numeric **Project ID**.
2. Uncomment `## X-Curse-Project-ID:` in [TimeToCraft.toc](TimeToCraft.toc) and set the Project ID.
3. Add a CurseForge API token as a GitHub repository secret named `CF_API_KEY` (`Settings -> Secrets and variables -> Actions`).
4. Tag and push a release:

```bash
git tag -a v1.0.0 -m "Release v1.0.0"
git push origin v1.0.0
```
