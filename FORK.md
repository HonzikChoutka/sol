# Personal fork of Sol

Upstream: [ospfranco/sol](https://github.com/ospfranco/sol). This fork isn't meant for pull requests.

## What's different

- **Pinned clipboard items.** In the clipboard view, ⌘P pins or unpins the selected item. Pinned items stay at the top and are never deleted automatically.
- **Clipboard retention.** Settings → General → *Delete unpinned clipboard items*: never, 1 day, 1 week, 1 month or 3 months, counted from when an item was last copied or pasted. Unpinned items are pruned on launch, on every copy, and hourly.
- **Batched history writes.** History is written to the Keychain at most once a second instead of on every change.
- **Faster to open and type in.** Showing the panel no longer re-registers the ⌘, hotkey with the WindowServer or (with one display) asks the frontmost app for its window over Accessibility. The app rescan on every show only refreshes running state unless the app list changed, so the search index survives. UI state is saved at most every 500 ms. The JS bundle ships as Hermes bytecode (upstream ships source), which cuts memory by about 80 MB.
- **Stall log.** Main-thread stalls over 50 ms are logged: `/usr/bin/log show --last 1d --predicate 'subsystem == "sol.perf"'` (in zsh, plain `log` is a different command).
- **No menu bar item leak.** One menu bar item is created and reused. See below.
- **Leak guard.** Every 10 minutes Sol logs its Mach port count and memory. Above 5,000 ports or 1 GB it restarts itself in the background, only while its panel is hidden and the Mac has been idle for 5 minutes. Clipboard history survives if *save history* is on. `/usr/bin/log show --last 1d --predicate 'subsystem == "sol.perf" AND category == "health"'`
- **No auto-updates.** Sparkle is off, so upstream releases can't replace this build.

## Menu bar item leak

Symptom: Sol is fast after a restart and gets slower over days or weeks.

With *Show upcoming event* on and nothing coming up, upstream creates a menu bar item every 30 s only to remove it again. On macOS 27 each one leaks its scene: 3 Mach ports and a `CAContext`. After 16 days Sol held 40,271 of them (121,193 ports, 530 MB). Every redraw then waited 33-40 ms on the WindowServer, so the main thread stalled for 200 ms every 30 s and for up to 1.3 s while Sol was opening.

`StatusBarItemManager` now keeps one item and only hides or shows it when an event appears or ends. Hiding and showing still leaks a few ports on macOS's side, but that is a few times a day instead of 2,880.

To check a running Sol: `scripts/check-leaks.sh`. To see what is leaking: `heap -s $(pgrep -x sol)`.

## Build and install

```sh
scripts/build-fork.sh            # build only
scripts/build-fork.sh --install  # build, then replace /Applications/Sol.app
```

The first install keeps the official app at `~/.local/share/sol-fork/Sol-upstream.app`. Each install moves the build it replaces to `~/.local/share/sol-fork/Sol-previous.app`.

After the first install, macOS treats this build as a different app:

- Grant Accessibility (and Calendar) again in System Settings → Privacy & Security.
- Allow Keychain access once ("Always Allow") so the fork can read your existing clipboard history.

`--install` makes sure the old Sol has really quit, and ends with `scripts/check-leaks.sh`, which fails if the old process is still the one running, if Sol holds over 2,000 ports, or if it gains ports while idle.

## Tests

```sh
bun test src/stores
scripts/check-leaks.sh   # against the running Sol, takes a minute
```

## Pulling upstream changes

```sh
git fetch upstream && git merge upstream/main && scripts/build-fork.sh --install
```
