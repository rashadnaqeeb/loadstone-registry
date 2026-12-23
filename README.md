# Access mod registry

A [Loadstone](https://github.com/rashadnaqeeb/loadstone) registry listing Rashad Naqeeb's
screen-reader accessibility mods. Each file in `loadstone-packages/` is a link to a mod's own
repository, which carries the mod's package files and publishes its releases; nothing here
changes when a mod releases. The community registry, github.com/bradjrenshaw/loadstone-registry,
links to this one, so a mod added here reaches everyone using it.

- Non-Visual Calculus, for Disco Elysium: github.com/rashadnaqeeb/NonVisualCalculus
- Stormwatcher, for Against the Storm: github.com/rashadnaqeeb/stormwatcher
- Brante Access, for The Life and Suffering of Sir Brante: github.com/rashadnaqeeb/brante-access
- Vision Not Included, for Oxygen Not Included: github.com/rashadnaqeeb/VisionNotIncluded
- Civ V Access, for Civilization V: github.com/rashadnaqeeb/Civ-V-Access
- Hand of Fate Access, for Hand of Fate: github.com/rashadnaqeeb/hand-of-fate-access
- 9 Kings Access, for 9 Kings: github.com/rashadnaqeeb/9kings-access
- Banner Saga Access, for The Banner Saga 1, 2 and 3: github.com/rashadnaqeeb/banner-saga-access

`loadstone-profile.json` brands a Loadstone build as "Rashad's Access Mods", a manager for
exactly these mods. It updates itself from this repo's releases.

## Releasing the app

On the Mac, `./release.sh` builds the Windows exe on GitHub's runners and the Mac app locally from
the same Loadstone commit. It signs the Mac app with the Developer ID certificate, then notarizes
and staples both the app and its disk image. It publishes release `v<Loadstone version>` with the
exe, the dmg and a `loadstone-release.json` listing both, then downloads them back to check them.
`--dry-run` does all of that except publishing and leaves the files in `dist/`. `--ref` picks the
Loadstone branch, tag or commit (default `master`), and `--notes-file` gives release notes.

Running copies update only to a newer Loadstone version, so a new release needs Loadstone's version
to have gone up. The Windows exe is not signed. The script needs the Loadstone checkout beside this
repo (or `LOADSTONE_DIR`), and the notarytool keychain profile `notary` (or `NOTARY_PROFILE`).

To list another mod, add a link file naming its repository and the package ids it provides, and
check it with `loadstone validate loadstone-packages`.
