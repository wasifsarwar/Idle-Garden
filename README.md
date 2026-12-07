# Sprout Idle Garden

[Play Sprout Idle Garden on GitHub Pages](https://wasifsarwar.github.io/Idle-Garden/)

Sprout Idle Garden is a single-player isometric garden built with Godot. Pick a ripe daisy, move its pot beside a sidewalk, and claim the first $10 reward. Your gardener walks along the sidewalks to the closest reachable bloom. Tap to harvest one flower or swipe to collect several.

## New in v2.2

- Open **Flowers → Seed packets** for California poppies at level 4, lavender at level 6, and bluebells at level 7. Each packet shows its bloom time and payout.
- Open **Ground → Grass colors** and try a streak of honey, lagoon, or russet across the island. Drag to preview the tiles and total cost, then release to paint. The same brush works on paving.
- In **Buildings → Decor**, preview a cedar bench, a songbird bath, or an amber lantern. After placing one, tap to turn it, move it, or sell it.
- Three butterflies visit gardens that suit them. For a first sighting, move the starter daisy next to a sidewalk. Open the field guide from **Help** or the level button for hints.
- Choose **Edit → Postcard** to frame the island. Pan and zoom, pick a border, and save a 4:3 PNG. On a phone, you can also press and hold the finished picture to save it.

## Redecorating your island

- Open **Ground → Land**, then tap adjoining water tiles. Land stays selected until you tap **Done** or pick another tool. Expand in any direction within a 13×13 island.
- Long-press a pot and drag it to another grass tile. Dropping it somewhere invalid puts it back. You can also use **Edit → Move**. Houses and pines can move, too.
- Open **Ground** for grass colors and paving finishes. Tap a tile to paint it, or drag to preview several tiles and release to buy the finishes. Painting under a pot preserves its upgrades and bloom time.
- Use **Flowers** to plant a new species. Tap a growing flower to inspect its timer, income, payout and upgrade. Harvesting earns garden XP. Tulips unlock at level 3 and sunflowers at level 5.
- Look in **Buildings** for another cottage after buying your first pine. Each cottage has its own gardener. Lay sidewalks separately and connect beds you want the gardener to reach.
- **Edit** contains gardener appearance, pronouns and removal. Check the refund before selling or discarding an item. **Help** contains the short controls guide.

## Accounts and saving

The browser saves guests automatically. In **Save**, choose **Continue with Google** or **Email me a sign-in link** to play the same account garden on another device. Current password players can use the existing-account option and link Google from inside their garden. When opening an email link on a second device, enter the email that requested it. The free Firebase project can send five passwordless sign-in emails a day. [Firebase Authentication limits](https://firebase.google.com/docs/auth/limits)

Account saves checkpoint automatically during play and retry after a lost connection. **Sync now** sends changes before switching devices. Competing edits prompt a choice. Signing out reopens that browser's guest garden. Guest backups can be restored locally.

V2.1 preserves the opening balance already held in an existing cloud garden. When a guest first opens a new cloud garden, up to $100 in guest coins and the island layout carry over. The full original guest garden stays on the device. Subsequent cloud saves check spending, earnings, the first-path reward and revisions. Each absence pays at most eight hours of passive income.

## Development

| If you’re changing… | Start here |
| --- | --- |
| Flowers, building prices or progression | `game/scripts/garden.gd` |
| Save versions and loading older gardens | `game/scripts/garden_save.gd` |
| Touch controls and island interactions | `game/scripts/island.gd` |
| Gardener routing and automatic harvests | `game/scripts/gardeners.gd` |
| Menus, tool choices and prices | `game/scripts/hud.gd` and `garden_catalog.gd` |
| Island artwork and models | `game/scripts/models.gd` assembles island objects. `mesh_parts.gd` builds their geometry and `flower_heads.gd` defines the seven blossoms. |
| Sign-in and save conflicts | `cloud/accounts.js` connects the dialog to Godot. `account-providers.js` handles sign-in, `garden-sync.js` handles conflicts and retries, and `garden-records.js` writes Firestore transactions. |
| Wallet validation | `cloud/economy.js` calculates checkpoints. `cloud/firestore.rules` checks them on the server. |
| Web builds and startup | `tools/prepare_web.py` prepares Pages exports, `runtime-loader.js` streams and caches the engine, and `standalone.py` builds the offline edition. |
| Browser playtests | `tools/browser-test.cjs` and `accounts-test.cjs` exercise the exported game using the shared `browser-harness.cjs`. |

Open `game/project.godot` in Godot 4.7.2, or run these commands from the repository root with its web templates installed.

```sh
python3 tools/check-game.py
python3 tools/test_web_export.py
node --test cloud/*.test.mjs tools/test-runtime-loader.cjs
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

The publish job requires every check, including Firestore wallet rules, to pass. It publishes the same artifact the browsers tested. Pushes never cancel each other, so every commit on `main` gets a full result; publishes run one at a time, and a run whose commit is no longer the tip of `main` leaves Pages to the newer run. When hosted account verification is requested, it waits for the live HTML to match that artifact before opening the game.

To reproduce one browser job against a local export and server, pass its scenario name. For example, `node tools/browser-test.cjs http://127.0.0.1:8000/ flowerbeds` runs the planting checks. The equivalent account command inside the Auth and Firestore emulators is `node tools/accounts-test.cjs "http://127.0.0.1:8000/?emulator=1" email`. Omitting the scenario runs the full suite. Use `python3 tools/check-game.py --jobs 1` for serial native debugging.
