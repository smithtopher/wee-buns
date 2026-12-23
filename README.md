# Wee Buns: A Belfast Caper

You're Ro Magill, courier for Nan Bridie's home bakery, and Crumb Corp wants to flatten the place and sell frozen soda bread. Save it by driving, dodging and occasionally ramming your way around an open-world Belfast built from real map data: the actual streets, buildings, bridges and hills.

![Ro standing in front of Belfast City Hall](docs/cityhall.jpg)
*On foot at Donegall Square North, facing City Hall.*

**Do the jobs.** Seven story missions take you from the morning bap run to a shipyard heist, by way of a getaway, a street race and a councillor with loose lips. Follow the teal marker to start one.

![The bakery van driving down Donegall Place towards City Hall](docs/donegall_place.jpg)
*The bakery van on Donegall Place. The giant bap is not optional.*

**Drive anything.** Hatchbacks, vans, black cabs, double-deckers and the odd supercar each have their own weight, grip and suspension. Bridge parapets will stop you. Lamp posts mostly won't.

![A sports car in front of a yellow shipyard gantry crane](docs/cranes.jpg)
*A Causeway GT below the shipyard cranes on Queen's Island.*

**See the sights.** Titanic Belfast, City Hall, the Albert Clock, the Grand Opera House, Queen's, the Custom House, the Europa Hotel, the Ulster Museum and the Waterfront Hall are all modelled by hand, and the shops in between have names worth slowing down for.

![Ro on the plaza in front of Titanic Belfast](docs/titanic.jpg)
*Titanic Belfast, with its name in steel on the plaza.*

![Ro on Great Victoria Street beside the Grand Opera House](docs/opera.jpg)
*Great Victoria Street and the Grand Opera House.*

![Ro looking up at the Europa Hotel, with the Grand Opera House beyond](docs/europa.jpg)
*The Europa Hotel, with the Grand Opera House just up the street.*

![Ro in the square in front of the Custom House](docs/custom.jpg)
*The Custom House and its speakers' steps.*

![Ro on the grass in Botanic Gardens facing the Ulster Museum](docs/museum.jpg)
*The Ulster Museum in Botanic Gardens: half classical, half concrete.*

**Mind the Peelers.** Crash into people, or borrow a car that isn't yours, and the police come after you. Break their line of sight and keep moving until they give up. Getting lifted costs £75.

![A police car on a wet street at night outside St Anne's Cathedral](docs/cathedral.jpg)
*A borrowed Peeler motor outside St Anne's Cathedral, in the rain, with three caps of heat.*

**Or just dander about.** Take taxi fares in a black cab, hunt for 24 Golden Fifteens, throw baps at passers-by, or watch the weather and the light change over the Lagan.

![Dusk over the Lagan with the Obel Tower on the skyline](docs/lagan.jpg)
*Dusk from the Queen Elizabeth Bridge, with the Lagan Lookout and the Obel Tower.*

| | On foot | Driving |
|---|---|---|
| **W A S D** | Move | Accelerate, brake, steer |
| **Space** | Jump | Handbrake |
| **Shift** | Run | |
| **Click** | Throw a bap | |
| **F** | Get in | Get out |
| **H / R / T** | | Horn / radio / taxi fares |
| **M / C / Esc** | Map / camera / pause | Map / camera / pause |

Game controllers work too.

## Download and build

Native macOS open-world game in Swift and Metal. No Xcode project needed, only the command-line tools.

**Play it:** download the zip from [Releases](https://github.com/smithtopher/wee-buns/releases). It isn't notarised, so if macOS blocks it, choose Open Anyway in System Settings > Privacy & Security.

**Release it:** every push to `main` is built and checked by GitHub Actions. Pushing a version tag also publishes a release: `git tag v1.2.0 && git push origin v1.2.0`.

- `./build.sh` builds `Wee Buns.app` (Intel and Apple Silicon)
- `Sources/` game code: `World` (map queries), `City` (meshes), `Renderer`/`Shaders`/`Textures`, `Physics` (suspension, tyres, collisions), `Game` (traffic, police, people), `Story` (jobs), `HUD`, `Audio`, `Tests`
- `Resources/belfast.dat` the converted city
- `Resources/tex/` photo-scanned CC0 materials from [Poly Haven](https://polyhaven.com); `tools/fetch_textures.sh` re-downloads them
- `tools/fetch.py` downloads the raw map data; `tools/convert/main.swift` turns it into `belfast.dat`
- `build/game`-style playtests: `"Wee Buns.app/Contents/MacOS/WeeBuns" --test walk|drive|traffic|police|jobs|map|perf|views|models|landmarks|buildings|physics|soak`, run from this folder (`SEED=n` varies the soak)

Known issue: the app was once seen closing by itself; cause not found. `--test soak` has not reproduced it, and map lookups are now guarded against out-of-range and non-finite positions, which were the likeliest triggers.

Map data © OpenStreetMap contributors, ODbL. Elevation: Terrain Tiles on AWS.
