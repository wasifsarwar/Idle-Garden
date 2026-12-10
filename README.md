# Sprout Idle Garden

[Play Sprout Idle Garden on GitHub Pages](https://wasifsarwar.github.io/Idle-Garden/)

Sprout Idle Garden is a single-player isometric garden built with Godot. Pick a ripe daisy, move its pot beside a sidewalk, and claim the first $10 reward. Your gardener walks along the sidewalks to the closest reachable bloom. Tap to harvest one flower or swipe to collect several.

On opening, **Loading game files** shows measured file-byte progress. **Preparing your garden** covers engine initialization, saved-data loading and the first rendered frame without a made-up percentage. The loading screen stays until the garden has drawn, including on cached visits.

## New in v3

- At garden level 3, open **Ground → Bridge** and tap water beside the island to lay a wooden bridge for $6 a tile. Like Land, Bridge stays selected until you tap **Done**.
- Gardeners walk across bridges and harvest flowers beside them. A pot beside a bridge connected to your house also qualifies for the first $10 reward.
- Bridges hold nothing, so keep pots, decor, paint and paving on land. Buy **Land** beside a bridge to start a new islet across the water. Selling a bridge refunds $3 and returns the water.
- Open **Buildings → Decor** for three working decorations. Each acts on its four neighboring tiles, and two of the same kind don't stack on one flower. The cedar bench, songbird bath and amber lantern stay decorative.
  - **Tiered fountain** ($20): neighboring flowers regrow one second faster, but never faster than a fully upgraded flower.
  - **Coffee cart** ($15): a gardener who stops beside it walks faster for 30 seconds.
  - **Garden lamp** ($25): neighboring flowers bloom larger and pay one level more per harvest.
- **Buildings → Pine** now shows that each pine adds $0.02/sec of idle income.
- Existing gardens open unchanged. In a signed-in garden, the cloud wallet also verifies bridges, the new decorations and lamp-lit harvests.

## Redecorating your island

Catalog buttons expand to keep wrapped item names, prices, and unlock hints inside their borders on narrow screens.

- Open **Ground → Land**, then tap any empty water tile in the 13×13 build area to start a detached islet or extend the shore. Land stays selected until you tap **Done** or pick another tool. From garden level 3, connect islets with **Ground → Bridge**. Gardeners need an unbroken route of sidewalks and bridges to harvest there.
- Long-press a pot and drag it to another grass tile. Dropping it somewhere invalid puts it back. You can also use **Edit → Move**. Houses, pines and decorations can move, too.
- Open **Ground** for grass colors and paving finishes. Tap a tile to paint it, or drag to preview several tiles and release to buy the finishes. Painting under a pot preserves its upgrades and bloom time.
- Use **Flowers** to plant a new species. Tap a growing flower to inspect its timer, income, payout and upgrade. Harvesting earns garden XP. Tulips unlock at level 3 and sunflowers at level 5. **Flowers → Seed packets** adds California poppies at level 4, lavender at level 6 and bluebells at level 7.
- Look in **Buildings** for another cottage after buying your first pine. Each cottage has its own gardener, who walks only the sidewalks and bridges connected to it. Connect the beds you want each gardener to reach.
- Tap a placed decoration to turn, move or sell it. Set a fountain or lamp beside flowers and a coffee cart beside your gardener's route.
- **Edit → Select pots** tends several flowerpots at once. Tap pots to select or clear them, then open **Actions** to harvest the ripe ones, raise each pot one level, sell them or move them together. Maxed pots are skipped, and selling always leaves at least one pot. A group move keeps the pots' spacing. Tap the pot to place, then a tile, then **Move here** or the tile again. Batches apply only while their quote is current, and leaving the game cancels an unconfirmed sheet or destination. Selections aren't saved.
- **Edit** contains gardener appearance, pronouns and removal. Removing an item sells it after you confirm the quoted refund. **Edit → Postcard** fits the whole garden inside a 4:3 frame, including houses, trees and bridges. Drag or zoom to adjust the composition; leaving postcard mode restores your previous view. **Help** contains the short controls guide and the butterfly field guide.

After making a postcard, use the image-sharing option on supported browsers. On iPhone, choose **Save Image** in the native share sheet when available, or touch and hold the preview to save it to Photos. **Download PNG** remains available for saving a file. Websites cannot write directly to your photo library without a system action.

## Accounts and saving

The browser saves guests automatically. In **Save**, choose **Continue with Google** or **Email me a sign-in link** to play the same account garden on another device. Current password players can use the existing-account option and link Google from inside their garden. When opening an email link on a second device, enter the email that requested it. The free Firebase project can send five passwordless sign-in emails a day. [Firebase Authentication limits](https://firebase.google.com/docs/auth/limits)

Account saves checkpoint automatically during play and retry after a lost connection. **Sync now** sends changes before switching devices. Competing edits prompt a choice, which still applies if another device saves first. Signing out reopens that browser's guest garden. Guest backups can be restored locally.

V2.1 preserves the opening balance already held in an existing cloud garden. When a guest first opens a new cloud garden, up to $100 in guest coins and the island layout carry over. The full original guest garden stays on the device. Subsequent cloud saves check spending, earnings, the first-path reward and revisions. Each absence pays at most eight hours of passive income.

## Development

| If you’re changing… | Start here |
| --- | --- |
| Flowers, building prices, progression, bridges, fountains or lamps | `game/scripts/garden.gd` |
| Save versions and loading older gardens | `game/scripts/garden_save.gd` |
| Touch controls and island interactions | `game/scripts/island.gd` |
| Gardener routing, coffee cart speed-ups and automatic harvests | `game/scripts/gardeners.gd` |
| Menus, tool choices and prices | `game/scripts/hud.gd` and `garden_catalog.gd` |
| Island artwork and models | `game/scripts/models.gd` assembles island objects, including bridges, and `mesh_parts.gd` builds their geometry. `furnishings.gd` models the decorations and describes their effects. `flower_heads.gd` defines the seven blossoms. |
| Sign-in and save conflicts | `cloud/accounts.js` connects the dialog to Godot. `account-providers.js` handles sign-in, `garden-sync.js` handles conflicts and retries, and `garden-records.js` writes Firestore transactions. |
| Wallet validation | `cloud/economy.js` calculates checkpoints, including bridges, decorations and lamp-lit harvests. `cloud/firestore.rules` checks them on the server. |
| Web builds and startup | `tools/prepare_web.py` prepares Pages exports, `runtime-loader.js` streams and caches the engine, and `standalone.py` builds the offline edition. |
| Native tests | `tools/check-game.py` runs every `game/tests/test_*.gd` suite in its own temporary garden, so a new suite needs no registration. For example, `test_bridges.gd` covers bridge placement, routing, refunds and saves. `test_glyphs.gd` fails when a string in `game/scripts` uses a character the UI font (Open Sans SemiBold) cannot draw, such as `→`, and names the file, line and code point. |
| Browser playtests | `tools/browser-test.cjs` and `accounts-test.cjs` exercise the exported game using the shared `browser-harness.cjs`. |

Open `game/project.godot` in Godot 4.7.2, or run these commands from the repository root with its web templates installed.

```sh
python3 tools/check-game.py
python3 tools/test_web_export.py
node --test cloud/*.test.mjs tools/test-runtime-loader.cjs tools/test-postcard-share.cjs tools/test-startup.cjs
mkdir -p web
godot --headless --path game --export-release Web ../web/index.html
python3 tools/prepare_web.py web
npm install --prefix /tmp/garden-tools firebase@11.10.0 esbuild@0.25.12
NODE_PATH=/tmp/garden-tools/node_modules node tools/build-accounts.cjs web
python3 -m http.server 8000 --directory web
```

Open `http://localhost:8000`. For an offline, local-save desktop copy, run `python3 tools/standalone.py web Sprout-Idle-Garden.html`.

## Pre-push tests

From the repository root, run `ruby tools/preflight.rb` for the full local release suite. The runner reads the workflow’s pinned versions and scenario matrix, copies your current source into a temporary directory, and executes the same named shell steps as GitHub Actions. A missing prerequisite or failed check returns a nonzero exit code.

| Command | Coverage |
| --- | --- |
| `ruby tools/preflight.rb quick` | Packaging, cloud unit tests, native Godot suites, a clean web export, and the actual exported engine’s cold and cached loads. |
| `ruby tools/preflight.rb accounts/email` | Quick checks plus the bundled game in Chrome, Firebase Auth and Firestore emulators, email-link handoff, and offline conflict resolution. |
| `ruby tools/preflight.rb full` | Quick checks, real wallet rules, all three garden and three account scenarios, and the Chrome and WebKit benchmarks. |

Run `ruby tools/preflight.rb --help` for individual scenarios. Each scenario gets the same fixture and test command as its hosted job. Local scenarios run in sequence so they can reuse the fixed emulator ports and give each benchmark the machine to itself.

On macOS, use Ruby, Python 3, Node.js with npm, and Godot 4.7.2 with its web export templates. Set `GODOT` to the editor executable if it’s outside your PATH or Applications folder. The browser and emulator tests also use Chrome and a JDK (Actions uses Java 21). The first full run downloads npm tools, the emulator and WebKit, and public benchmark fixtures. Run it in a terminal that can listen on localhost. The account and wallet checks use the demo Firebase project. Publishing to Pages and verifying the live site remain hosted steps.

## Release checks

Every push to `main` builds the Pages export once. Native tests run alongside the export. Once the artifact is ready, separate runners play it and measure it.

| Check | Parallel work |
| --- | --- |
| Garden | Starter island, planting and upgrades, landscaping and postcards. Each scenario reopens its saved garden. |
| Accounts | Sign-in and private saves, email links and offline conflicts, and migration of an existing account. Each job has its own Firebase emulators. |
| Performance | Chrome startup, Chrome frame timings, and WebKit frame timings. Baseline and candidate samples run sequentially within each benchmark on the same runner. |

The mobile frame profiler times the drag, plant, and land actions, then checks the two IndexedDB save slots **outside** each timing sample. To reproduce the Chrome job locally, run `ruby tools/preflight.rb profile/chrome`.

Pull requests to `main` run the same suite. The **Release gate** job passes only when every check, including Firestore wallet rules, succeeds. The `main` branch ruleset requires that gate before merging and blocks force pushes and branch deletion. Publishing also waits for the gate and never runs for pull requests. It publishes the same artifact the browsers tested. Pushes never cancel each other, so every commit on `main` gets a full result; publishes run one at a time, and a run whose commit is no longer the tip of `main` leaves Pages to the newer run. When hosted account verification is requested, it waits for the live HTML to match that artifact before opening the game.

To reproduce one browser job against a local export and server, pass its scenario name. For example, `node tools/browser-test.cjs http://127.0.0.1:8000/ flowerbeds` runs the planting checks. The equivalent account command inside the Auth and Firestore emulators is `node tools/accounts-test.cjs "http://127.0.0.1:8000/?emulator=1" email`. Omitting the scenario runs the full suite. Use `python3 tools/check-game.py --jobs 1` for serial native debugging.

The [playtest and expansion plan](PLAN.md) tracks Muntaha’s acceptance checks, the proposed 1000×1000 world, and progression pricing.
