#!/bin/sh
# Downloads the CC0 photo-scanned materials from Poly Haven into Resources/tex.
cd "$(dirname "$0")/../Resources" && mkdir -p tex
for n in asphalt_04 factory_brick concrete_wall_008 roof_slates_03 concrete_pavement leafy_grass sandstone_blocks_08 bark_brown_02 white_stucco asphalt_02 red_brick_03; do for m in diff nor_gl rough; do echo "$n $m"; done; done |
xargs -P 8 -n 2 sh -c '[ -s "tex/$0_$1.jpg" ] || curl -sSf -m 90 -A texture-fetch/1.0 -o "tex/$0_$1.jpg" "https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/$0/$0_$1_1k.jpg" || echo "missing $0 $1"'
