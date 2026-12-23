**TimeToCraft: Forever** is a lightweight, zero-dependency crafting timer addon for **World of Warcraft: Forever** (`16001`) that previews total batch craft time before you start and displays a live batch countdown while crafting.

### Features

- **Batch Craft Time Preview:** Displays the total estimated time for your selected recipe and quantity directly inside the Professions, TradeSkill, and Craft windows.
- **Native Blizzard Progress Bar Style:** Reuses the active profession's animated skill bar texture for total batch progress paired with a sweeping golden glow for per-item progress.
- **Floating Batch Cast Bar:** Replaces the default Blizzard cast bar during active crafts with a live batch progress bar (`Item — completed / total (%)`) and remaining time countdown.
- **Automatic Cast Time Learning:** Remembers observed recipe cast durations in `TimeToCraftDB` across sessions when spell metadata is unavailable.
- **Zero Dependencies & Zero Clutter:** Works out of the box with no external libraries, no minimap button, and no setup required.

### Slash Commands

- `/ttc` or `/timetocraft` — Show active UI hook status and count of learned recipe cast times.
- `/ttc reset` — Clear all saved recipe cast times.
