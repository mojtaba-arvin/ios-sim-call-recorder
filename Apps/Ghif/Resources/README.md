# Ghif brand assets

Place the Ghif-owned asset catalog at `BrandAssets.xcassets` in this directory.

Required for a real Ghif build:
- `BrandAssets.xcassets/GhifAppIcon.appiconset/Contents.json`
- A valid, opaque 1024×1024 PNG referenced by that app-icon set.

Additional color/image sets may be supplied in the same catalog. The catalog is optional for the standalone target and is included in the Ghif target when present.

If no owner catalog is present, the CI simulator build creates a clearly test-only neutral icon fixture in the workspace; it is never committed or used for distribution. If an owner catalog is present, CI uses it only with test-only bundle IDs. A real build must use the Ghif-owned catalog from the same source revision. The app-group identifier in both Ghif entitlements must also be registered to the owner-controlled Apple Developer Team before signing. No signing material belongs in this repository.
