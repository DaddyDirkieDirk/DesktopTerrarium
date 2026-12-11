Combinations: put CombinationData .tres files here (species_a + species_b close together for required_time -> result_id is discovered).
The code (Content, Terrarium._update_combos) is kept but nothing uses it right now: weeds are no longer species (see content/weeds/weeds.json),
so a combination currently only works between critters (species ids). See scripts/data/combination_data.gd.
