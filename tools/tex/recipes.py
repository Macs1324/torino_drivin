"""Scanned surfaces: which source becomes which texture set, at what size and colour. Colours: torino-look.md section 4."""

# name: (source, longest side, options). Options: to = mean sRGB, sat, contrast, flat, rough = mean roughness, height
# A set without `to` is neutral: mean linear luminance 0.5, so a material's colour is applied as a tint.
SETS = {
    # ground, 4K
    "slab_road":     ("acg:PavingStones128", 4096, dict(to="7a7973", sat=0.45, contrast=0.55, flat=0.0, rough=0.55, height=1)),
    "slab_walk":     ("acg:PavingStones126B", 4096, dict(to="96958f", sat=0.4, contrast=0.9, flat=0.6, rough=0.65, height=1)),
    "sett_porphyry": ("acg:PavingStones051", 4096, dict(to="86685c", sat=0.85, contrast=0.85, flat=0.5, rough=0.70, height=1)),
    "asphalt":       ("acg:Asphalt025C", 4096, dict(to="585755", sat=0.6, contrast=0.7, flat=0.8, rough=0.85, height=1)),
    # ground, 2K
    "slab_arcade":   ("ph:floor_tiles_02", 2048, dict(to="8a8885", sat=0.3, contrast=0.8, flat=0.6, rough=0.45, height=1)),
    "slab_dark":     ("ph:granite_tile", 2048, dict(to="5a5b5e", sat=0.6, flat=0.5, rough=0.45, height=1)),
    "slab_crazy":    ("ph:pavement_02", 2048, dict(to="8c8378", sat=0.5, flat=0.4, rough=0.7, height=1)),
    "sett_square":   ("acg:PavingStones070", 2048, dict(to="78726a", sat=0.7, flat=0.5, rough=0.70, height=1)),
    "sett_worn":     ("acg:PavingStones151", 2048, dict(to="7a6a5c", sat=0.7, flat=0.5, rough=0.72, height=1)),
    "sett_dark":     ("ph:patterned_cobblestone", 2048, dict(to="62564f", sat=0.9, flat=0.5, rough=0.70, height=1)),
    "cobble_river":  ("ph:patterned_cobblestone_02", 2048, dict(to="6f655c", sat=0.7, flat=0.5, rough=0.75, height=1)),
    "cobble_bank":   ("ph:cobblestone_large_01", 2048, dict(to="80786a", sat=0.6, flat=0.5, rough=0.85, height=1)),
    "asphalt_worn":  ("ph:asphalt_02", 2048, dict(to="5c5b59", sat=0.6, contrast=0.9, flat=0.4, rough=0.85, height=1)),
    "asphalt_crack": ("acg:Asphalt026C", 2048, dict(to="54534f", sat=0.6, flat=0.5, rough=0.87, height=1)),
    "asphalt_patch": ("ph:clean_asphalt", 2048, dict(to="474748", sat=0.5, flat=0.5, rough=0.88, height=1)),
    "gravel":        ("acg:Gravel040", 2048, dict(to="857e72", sat=0.6, flat=0.6, rough=0.9, height=1)),
    "grass":         ("acg:Grass001", 2048, dict(to="4a5a2c", sat=0.45, flat=0.6, rough=0.85, height=1)),
    "grass_leafy":   ("ph:leafy_grass", 2048, dict(to="5c5e36", sat=0.5, flat=0.6, rough=0.88, height=1)),
    "park_dirt":     ("ph:park_dirt", 2048, dict(to="7e6d52", sat=0.55, flat=0.6, rough=0.92, height=1)),
    "leaf_litter":   ("ph:forest_leaves_02", 2048, dict(to="6e5c3a", sat=0.45, flat=0.6, rough=0.9, height=1)),
    "concrete":      ("acg:Concrete034", 2048, dict(to="8f8d88", sat=0.5, rough=0.8)),
    "terrazzo":      ("acg:Terrazzo003", 1024, dict(to="6c6a68", sat=0.4, rough=0.3)),
    "tiles_check":   ("acg:Tiles074", 1024, dict(rough=0.25, to="7d7265")),
    # walls, 2K
    "plaster_smooth": ("acg:Plaster001", 2048, dict(contrast=0.8, sat=0.5, flat=0.5, rough=0.90)),
    "plaster_fine":   ("ph:plastered_wall", 2048, dict(contrast=0.8, sat=0.4, flat=0.5, rough=0.90)),
    "plaster_aged":   ("ph:grey_plaster", 2048, dict(contrast=0.6, sat=0.35, flat=0.5, rough=0.90)),
    "plaster_rough":  ("acg:Plaster003", 2048, dict(contrast=0.9, sat=0.5, flat=0.4, rough=0.90)),
    "plaster_soot":   ("ph:plastered_wall_03", 2048, dict(contrast=0.8, sat=0.5, flat=0.4, rough=0.90)),
    "plaster_broken": ("ph:damaged_plaster", 2048, dict(to="a5957f", sat=0.75, flat=0.3, rough=0.9, height=1)),
    "brick_red":      ("ph:medieval_red_brick", 2048, dict(to="9e5842", sat=0.55, flat=0.5, rough=0.85, height=1)),
    "brick_roman":    ("ph:church_bricks_03", 2048, dict(to="94694f", sat=0.55, flat=0.5, rough=0.88, height=1)),
    "brick_palazzo":  ("acg:Bricks097", 2048, dict(to="8e5a45", sat=0.55, flat=0.5, rough=0.86, height=1)),
    "stone_blocks":   ("ph:large_sandstone_blocks_01", 2048, dict(to="a49c8f", sat=0.35, contrast=0.75, flat=0.5, rough=0.80, height=1)),
    "stone_ashlar":   ("ph:marble_01", 2048, dict(to="b2aa9d", sat=0.4, flat=0.4, rough=0.72, height=1)),
    "granite":        ("acg:Granite001A", 2048, dict(to="aca59c", sat=0.35, contrast=0.8, rough=0.60)),
    "granite_grey":   ("acg:Granite005A", 2048, dict(to="8c8b8a", sat=0.4, contrast=0.85, rough=0.55)),
    "travertine":     ("acg:Travertine009", 2048, dict(to="cdb8a0", sat=0.5, contrast=0.9, rough=0.55)),
    "marble_white":   ("acg:Marble012", 2048, dict(to="d7d4ce", sat=0.4, contrast=0.8, rough=0.25)),
    "marble_black":   ("acg:Marble016", 2048, dict(to="343434", sat=0.5, rough=0.22)),
    # roofs
    "roof_coppi":     ("ph:clay_roof_tiles", 2048, dict(to="7a5240", sat=0.45, contrast=0.75, flat=0.5, rough=0.90, height=1)),
    "roof_coppi_new": ("ph:clay_roof_tiles_02", 2048, dict(to="8c5c46", sat=0.45, contrast=0.8, flat=0.5, rough=0.88, height=1)),
    "roof_slate":     ("acg:RoofingTiles003", 2048, dict(to="666a68", sat=0.15, contrast=0.8, flat=0.4, rough=0.6, height=1)),
    # joinery and metal
    "wood_painted":  ("acg:PaintedWood009C", 1024, dict(contrast=0.6, sat=0.3, flat=0.4, rough=0.60)),
    "metal_painted": ("acg:PaintedMetal004", 1024, dict(contrast=0.25, sat=0.0, flat=0.5, rough=0.45, metal=0.0)),
    "metal_brushed": ("acg:Metal032", 1024, dict(contrast=1.0, sat=0.0, rough=0.35)),
    "metal_cast":    ("acg:Metal049A", 1024, dict(contrast=1.0, sat=0.0, rough=0.30)),
    "metal_plate":   ("ph:metal_plate", 1024, dict(to="5f5e5b", sat=0.3, rough=0.5)),
    "metal_grate":   ("ph:metal_grate_rusty", 1024, dict(to="5d544a", sat=0.4, rough=0.65)),
    "rust":          ("acg:Rust004", 1024, dict(to="5e3d2a", sat=0.8, rough=0.85)),
    # bark
    "bark_plane":    ("ph:bark_platanus", 2048, dict(to="82806a", sat=0.6, flat=0.2, rough=0.9, height=1)),
    "bark_lime":     ("acg:Bark012", 2048, dict(to="6a6252", sat=0.45, flat=0.4, rough=0.92, height=1)),
    "bark_dark":     ("ph:bark_willow", 2048, dict(to="5a5044", sat=0.6, flat=0.4, rough=0.92, height=1)),
    # car interior
    "leather":       ("acg:Leather037", 1024, dict(contrast=1.0, sat=0.0, rough=0.5)),
    "fabric":        ("acg:Fabric061", 1024, dict(contrast=1.0, sat=0.0, rough=0.9)),
    "plastic":       ("acg:Plastic006", 1024, dict(contrast=0.1, sat=0.0, rough=0.55)),
}
