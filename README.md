# Wee Buns: A Belfast Caper

Native macOS open-world game in Swift and Metal. No Xcode project needed, only the command-line tools.

**Play it:** download the zip from [Releases](https://github.com/smithtopher/wee-buns/releases). It isn't notarised, so if macOS blocks it, choose Open Anyway in System Settings > Privacy & Security.

**Release it:** every push to `main` is built and checked by GitHub Actions. Pushing a version tag also publishes a release: `git tag v1.2.0 && git push origin v1.2.0`.

- `./build.sh` builds `Wee Buns.app` (Intel and Apple Silicon)
- `Sources/` game code: `World` (map queries), `City` (meshes), `Renderer`/`Shaders`/`Textures`, `Physics` (suspension, tyres, collisions), `Game` (traffic, police, people), `Story` (jobs), `HUD`, `Audio`, `Tests`
- `Resources/belfast.dat` the converted city
- `Resources/tex/` photo-scanned CC0 materials from [Poly Haven](https://polyhaven.com); `tools/fetch_textures.sh` re-downloads them
- `tools/fetch.py` downloads the raw map data; `tools/convert/main.swift` turns it into `belfast.dat`
- `build/game`-style playtests: `"Wee Buns.app/Contents/MacOS/WeeBuns" --test walk|drive|traffic|police|jobs|map|perf|views|models|physics|soak`, run from this folder (`SEED=n` varies the soak)

Known issue: the app was once seen closing by itself; cause not found. `--test soak` has not reproduced it, and map lookups are now guarded against out-of-range and non-finite positions, which were the likeliest triggers.

Map data © OpenStreetMap contributors, ODbL. Elevation: Terrain Tiles on AWS.
