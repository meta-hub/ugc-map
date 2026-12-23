-- The places players can choose to start at, in the order they are listed.
-- Edit these for your server, then `restart spawn`.
--
--   id       kept in players' records as their last choice: don't reuse one
--   name     and region, about: what the page shows
--   x, y     where, in game coordinates
--   z        the ground's height there plus 1. Without it the player's game
--            looks for the ground when they arrive, which takes a few seconds
--   heading  which way they face, in radians (optional)
--
-- Keep them on open ground: without a z, a place under a roof is the roof.
SPAWNS = {
    { id = "beach", name = "Ocean Beach", region = "Vice City beachfront", about = "Sand, neon and the busiest strip in the city.", x = 1979.0, y = 266.0 },
    { id = "downtown", name = "Downtown", region = "Vice City centre", about = "Towers, traffic and a park by the water.", x = -415.0, y = 91.0 },
    { id = "airport", name = "Airport", region = "Vice City International", about = "Fresh off the plane, west of the city.", x = -1889.0, y = -729.0 },
    { id = "lento", name = "Key Lento", region = "Leonida Keys", about = "An island town, starting on the sand.", x = -2418.0, y = -6082.0 },
    { id = "grassrivers", name = "Grassrivers", region = "Southern wetlands", about = "Tall grass and shallow water, beside an airstrip.", x = -2900.0, y = -4415.0 },
    { id = "ambrosia", name = "Ambrosia", region = "Inland town", about = "Farm country, west of Lake Leonida.", x = -3103.0, y = 4212.0 },
    { id = "gellhorn", name = "Port Gellhorn", region = "West coast town", about = "A seaside town on the far side of the state.", x = -6729.0, y = 3583.0 },
    { id = "kalaga", name = "Mount Kalaga", region = "National park", about = "Hills, dirt tracks and a long way to the city.", x = -3429.0, y = 6371.0 },
}
