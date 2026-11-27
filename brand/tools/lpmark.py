"""Lakeport 'Origami Vessel' mark geometry on a 64-unit canvas.
Swiss 45-degree construction: every diagonal sits at exact 45 degrees, every
negative-space channel is 4 units wide, and the mark fills an exact 44x44 square
centered at (32, 32). Twin right-triangular sails (3:2 ratio) stand above the
waterline (y = 34..38) and mirror into two bold tapered reflection bands below
(y = 38..54). All coordinates are even integers on the 64-unit grid."""

GRID = 64.0
X0, X1 = 10.0, 54.0          # width = 44, centered at x = 32
Y0, Y1 = 10.0, 54.0          # height = 44, centered at y = 32
WIDTH = X1 - X0
HEIGHT = Y1 - Y0
SAIL_BASE = 34.0             # bottom edge of both sails (upper edge of water)
REFL_TOP = 38.0              # top edge of first reflection band (lower edge of water)
WATER = REFL_TOP - SAIL_BASE # 4 units of open water
WL = (SAIL_BASE + REFL_TOP) / 2.0  # 36.0 waterline centerline
MAST_L, MAST_R = 26.0, 30.0  # 4-unit vertical mast channel

# Upper sails (Deep on light / Foam on dark)
# Main sail (right): 24x24 45-degree triangle; Jib sail (left): 16x16 45-degree triangle (3:2)
UPPER_PATH = "M30 10L54 34H30ZM26 18V34H10Z"

# Lower lake reflection (Lake on light / Shallows on dark)
# Two symmetric 45-degree tapered reflection bands (6u tall each, 4u gap)
REFL_PATH = (
    "M10 38H54L48 44H16Z"
    "M20 48H44L38 54H26Z"
)

# Pixel-snapped 16x16 favicon (exact 45-degree integer grid, 1px margin, 1px mast/water/band gaps)
FAV_UPPER = "M7 1L15 9H7ZM6 4V9H1Z"
FAV_REFL = "M1 10H15L13 12H3ZM4 13H12L10 15H6Z"
