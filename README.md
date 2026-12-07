# Sprout Idle Garden

Sprout Idle Garden is a single-player isometric flower garden built in Godot 4.7.2. Pick the first daisy, move its pot beside the cottage path, and let the gardener take the next harvest. The first path reward buys a land tile and a second pot.

## Play

[Open Sprout Idle Garden on GitHub Pages](https://wasifsarwar.github.io/Idle-Garden/)

Tap a ripe flower to collect $2. Long-press a pot to move it, or choose **Move**, tap the pot, then tap a marked grass tile. The gardener follows paving connected to the cottage and harvests neighboring blooms. **Land**, **Path**, and **Daisy** show legal placements and prices. Once you claim the path reward and own two pots, a $12 pansy unlocks. Daisies bloom every seven seconds, pay $2 per harvest and earn one cent per second. Pansies bloom every eleven seconds, pay $5 and earn three cents per second. Passive income begins after your first harvest. Swipe across multiple ripe pots or tap an individual flower. Growing your first pansy unlocks an $18 pine that occupies one empty grass tile and adds two cents per second to the garden. These timings and prices are prototype settings.

Planting a pine unlocks a $36 cottage. Build it beside connected paving to bring another gardener to the island.

Guests can play immediately with automatic saves in this browser. Open **Save → Create account** to keep a private cloud copy of the current garden. Sign in with that email and password on a second device to open it. During play, signed-in gardens checkpoint about once a minute and retry after a lost connection. **Sync now** sends the latest checkpoint before switching devices. If both devices progressed independently, the player chooses which garden to keep. Signing out returns to the guest garden on that device. **Backup options** also supports manual export and restore. Away earnings accrue for up to eight hours per absence. A second tab waits while the first garden is open in browsers that support Web Locks.

## Run and publish

Open `game/project.godot` in Godot 4.7.2 and press F6 on the Island scene, or F5 from the editor. With matching web export templates installed, run from the repository root:

```sh
godot --headless --path game --import
godot --headless --path game --script tests/test_garden.gd -- "$(mktemp -d)"
mkdir -p web
godot --headless --path game --export-release Web ../web/index.html
python3 tools/prepare_web.py web
npm install --prefix /tmp/garden-tools firebase@11.10.0 esbuild@0.25.12
NODE_PATH=/tmp/garden-tools/node_modules node tools/build-accounts.cjs web
python3 -m http.server 8000 --directory web
```

Open `http://localhost:8000`. To make a single HTML file for a current desktop browser, run `python3 tools/standalone.py web Sprout-Idle-Garden.html`. The hosted build uses standard Godot web files and a stable browser storage location. Local-file storage varies by browser.

The Pages workflow builds from source on pushes to main. After the phone playtest passes, it publishes the export to the Pages source branch, `gh-pages`, and requests a Pages build.
