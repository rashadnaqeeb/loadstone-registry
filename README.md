# Access mod registry

A [Loadstone](https://github.com/rashadnaqeeb/loadstone) registry listing Rashad Naqeeb's
screen-reader accessibility mods. Each file in `loadstone-packages/` is a link to a mod's own
repository, which carries the mod's package files and publishes its releases; nothing here
changes when a mod releases. The community registry, github.com/bradjrenshaw/loadstone-registry,
links to this one, so a mod added here reaches everyone using it.

- Non-Visual Calculus, for Disco Elysium: github.com/rashadnaqeeb/NonVisualCalculus
- ATS Accessibility, for Against the Storm: github.com/rashadnaqeeb/ats-accessibility-mod
- Brante Access, for The Life and Suffering of Sir Brante: github.com/rashadnaqeeb/brante-access
- Vision Not Included, for Oxygen Not Included: github.com/rashadnaqeeb/VisionNotIncluded
- Civ V Access, for Civilization V: github.com/rashadnaqeeb/Civ-V-Access
- Hand of Fate Access, for Hand of Fate: github.com/rashadnaqeeb/hand-of-fate-access

`loadstone-profile.json` brands a Loadstone build as a manager for exactly these mods. Build it
from the Loadstone checkout:

```
scripts/build_macos_app.sh --profile ../loadstone-registry/loadstone-profile.json \
    --name "Rashad's Access Mods" --bundle-id com.rashad.accessmods --out dist --dmg dist/AccessMods.dmg
```

To list another mod, add a link file naming its repository and the package ids it provides, and
check it with `loadstone validate loadstone-packages`.
