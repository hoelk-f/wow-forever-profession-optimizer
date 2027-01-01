<p align="left">
  <img src="assets/logo.jpg" alt="Profession Optimizer logo" width="96" height="96" />
</p>

# Profession Optimizer

Standalone profession leveling route optimizer and auction house scanner for **WoW Forever 1.60.1** (Interface `16001`). Supports **English** and **German** automatically based on your game client locale.

---

## Features

- **4 Planning Goals** (*Settings → Route goal*):
  - **Net cost** (default): minimizes total spend after estimated AH/vendor proceeds.
  - **Upfront spend**: minimizes gold needed upfront for missing materials, training, and patterns.
  - **Fastest Route**: minimizes total craft attempts including intermediate crafts and reserve.
  - **Inventory First**: prioritizes using materials already in your bags (up to +10% upfront gold, no extra crafts).
- **Full-range planning across rank caps**: plan directly from e.g. `40 / 75` to `300`, including rank transitions, trainer fees, books, quests, and subcrafts.
- **Built-in WoW Forever 1.60.1 (Build 71619) catalog**: 2,220 recipes with skill-up thresholds and trainer fees.
- **90% route completion reserve**: calculates craft reserves targeting at least 90% probability across the whole route when skill-up chances are known.
- **Built-in Auction House Scanner** (**PO Scan** tab at the AH): full scan via `C_AuctionHouse.ReplicateItems()`, 30-day price history charts, and watchlist. Optionally shares scans with **Crafting Intelligence** (`CraftingIntelligence`) and supports **Auctionator** as a fallback price source.
- **Live Shopping & Craft Progress Tracking:** The **Shopping** list automatically updates `Bags`, remaining `Buy` counts, and estimated costs as your bags change (e.g. looting mail, buying from AH/vendors) without resetting your route. Completed materials and finished **Skill path** craft steps show live progress (`4/15×`, `✓ 15×`) and are highlighted in grey once done.
- **Account-wide gold header**: top-left balance shows the total gold across all known characters; hover to inspect per-character balances. Route budgets still use only the active character's gold.
- **Regional `Sold/day (AH)` included automatically**:
  - Bundles twice-weekly updated regional **EU & US** `Sold/day` data in `SalesData.lua` (valid for 14 days).
  - If you have **TradeSkillMaster (TSM)** + TSM Desktop App installed, live `DBRegionSoldPerDay` values are automatically preferred.
  - Items with known `Sold/day (AH)` below **50 units/day** only count vendor proceeds for surplus calculations (protecting you from illiquid AH flips).

---

## Installation

### Via Addon Manager (Recommended)
Install **Profession Optimizer** via CurseForge, Wago Addons, or WowUp (select **WoW Forever** as the game flavor). Updates to both addon code and twice-weekly `Sold/day` data arrive automatically.

### Manual Installation from GitHub Releases
1. Close World of Warcraft completely.
2. Download the latest `ProfessionOptimizer-*.zip` from [GitHub Releases](https://github.com/hoelk-f/wow-forever-profession-optimizer/releases).
3. Extract `ProfessionOptimizer` into:
   ```text
   World of Warcraft\_forever_\Interface\AddOns\ProfessionOptimizer
   ```
   Ensure `ProfessionOptimizer.toc` sits directly inside that folder.
4. Start WoW, press **K** → **Profession Optimizer** (or type `/po`).

---

## Quick Start

1. Open **Profession Optimizer** via **K**, the minimap menu, or `/po` (also `/profopt` or `/professionoptimizer`).
2. Click **Scan Professions** (`/po scan`) to read your professions, current skill levels, and bags.
3. Open **Settings → Auction house** to confirm your faction AH profile and sale fee (e.g. `5`%).
4. At your faction Auction House, open **PO Scan** and click **Start full scan**.
5. Pick a profession, enter your **Target** (e.g. `300`), and click **Plan Route**.
6. Review **Skill path**, **Shopping** (Shift-left-click any row to search in the AH Buy tab), and **Recipes**.

---

## Kurzübersicht (Deutsch)

- **Öffnen:** Über **K → Profession Optimizer**, das Minikarten-Menü oder `/po` (auch `/profopt`).
- **4 Planungsziele:** *Nettokosten*, *Vorab benötigt*, *Schnellste Route* und *Vorräte zuerst*.
- **Eigener AH-Scanner:** Reiter **PO Scan** im Auktionshaus mit Vollscan, 30-Tage-Preisverlauf und Merkliste.
- **Gesamtguthaben:** Oben links steht das Gesamtgold aller bekannten Charaktere; beim Überfahren mit der Maus erscheinen die Einzelstände.
- **Absatz/Tag (AH):** Regionale EU- und US-Daten werden zweimal wöchentlich automatisch mit dem Addon aktualisiert (14 Tage gültig). Ist **TSM** installiert, nutzt Profession Optimizer automatisch dessen Live-Werte. Bei bekanntem Absatz unter **50/Tag** zählt für Überschüsse nur der Händlerpreis.

---

## Commands

All commands start with `/po` (or `/profopt`, `/professionoptimizer`):

| Command | Action |
|---|---|
| `scan`, `ah`, `live`, `settings`, `diag`, `help` | Scan professions, open AH scanner, live character, settings, diagnostics, help |
| `target 300` | Plan from current skill to 300 |
| `known on` / `known off` | Restrict to learned recipes only, or allow learnable recipes (default) |
| `budget COPPER` / `reset` | Set spending limit / reset options and targets |
| `scale 90` | Set UI scale (55–135%) |
| `view 9` | Open separate price list and manual price editor |
| `auctionator on/off`, `tsm on/off` | Enable or disable optional fallback sources |

---

## Automated Publishing & Data Updates

- **CI (`.github/workflows/ci.yml`)**: checks TOC integrity and Lua 5.1 syntax on every push and pull request.
- **Sales Data Sync (`.github/workflows/update-sales.yml`)**: runs twice weekly (Tuesday & Friday 05:15 UTC) to refresh `SalesData.lua` (EU & US) and publish a new release when data changes.
- **Releases (`.github/workflows/release.yml`)**: builds clean ZIP packages via `BigWigsMods/packager` for GitHub Releases and CurseForge (and Wago Addons once `WAGO_API_TOKEN` and `X-Wago-ID` are configured).

---

## Data Credits & License

- **Code License:** [MIT License](LICENSE)
- **Regional Sales Data:** [Pricing data from TradeSkillMaster](https://tradeskillmaster.com) ([Public Data Terms](https://tradeskillmaster.com/public-data)).
- **Trainer Recipes & Fees:** Data from [Efficient Games](https://efficient.games), licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Recipe ingredients, outputs, and skill thresholds are derived from WoW Forever Build 71619 DB2 tables via Wago.
- World of Warcraft game content belongs to Blizzard Entertainment.
