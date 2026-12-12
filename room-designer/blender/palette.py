"""Default colors per item and part (the colors an item is added in).

Every part is recolorable in Rive; these are the starting values, copied
into art/manifest.json and from there into game/catalog_data.luau."""

DEFAULTS = {
    "sofa": {"body": "#2F8F8A", "accent": "#F4EEE4", "detail": "#8A5A3C"},
    "floor_lamp": {"detail": "#3B3D43", "accent": "#E2B13C", "glow": "#FFE6A3"},
    "tv_unit": {"body": "#C99A6B", "detail": "#8A5A3C", "accent": "#3B3D43", "glow": "#2E3F66"},
    "armchair": {"body": "#E2B13C", "accent": "#F4EEE4", "detail": "#8A5A3C"},
    "bed": {"body": "#C99A6B", "accent": "#9DB592", "detail": "#F7F1E6"},
    "coffee_table": {"body": "#C99A6B", "accent": "#C86B4E", "detail": "#8A5A3C"},
    "fridge": {"body": "#E4DED2", "accent": "#F7F1E6", "detail": "#3B3D43"},
    "bookshelf": {"body": "#C99A6B", "accent": "#C86B4E", "detail": "#2E3F66"},
    "wardrobe": {"body": "#E3C9A0", "accent": "#F7F1E6", "detail": "#8A5A3C"},
    "potted_plant": {"body": "#C86B4E", "accent": "#3F6B4B", "detail": "#5A4030"},
    "rug": {"body": "#C86B4E", "accent": "#F7F1E6", "detail": "#E2B13C"},
    "ac_unit": {"body": "#F7F1E6", "accent": "#DCD3C4", "detail": "#3B3D43"},
    "window": {"body": "#FFFFFF", "accent": "#9DB592", "detail": "#C99A6B", "glow": "#BFE0F2"},
    "picture": {"body": "#3B3D43", "accent": "#E3C9A0", "detail": "#C86B4E"},
    "wall_lamp": {"detail": "#3B3D43", "accent": "#E2B13C", "glow": "#FFE6A3"},
    "ceiling_fan": {"body": "#F7F1E6", "accent": "#C99A6B", "detail": "#3B3D43", "glow": "#FFE6A3"},
}
