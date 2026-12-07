extends Node
## The player's resources and catch log. Resources are plain ids ("fish" for now);
## later phases add more (building stages spend them via can_afford / spend).

signal changed

## Resources that were removed from the game; old saves may still hold them, and they are dropped on load.
const REMOVED := ["flour"]

## Resource id -> amount.
var amounts := {}
## Fish id -> how many of that kind have been caught.
var caught := {}


func get_amount(id: String) -> int:
	return int(amounts.get(id, 0))


func add(id: String, amount: int) -> void:
	amounts[id] = get_amount(id) + amount
	changed.emit()


func can_afford(costs: Dictionary) -> bool:
	for id in costs:
		if get_amount(str(id)) < int(costs[id]):
			return false
	return true


## Spends `costs` ({"fish": 20, ...}) if the player has enough. Returns whether it did.
func spend(costs: Dictionary) -> bool:
	if not can_afford(costs):
		return false
	for id in costs:
		amounts[str(id)] = get_amount(str(id)) - int(costs[id])
	changed.emit()
	return true


## Records one catch: bumps the catch log and adds the fish's value to "fish".
func record_catch(fish: FishData) -> void:
	caught[fish.id] = int(caught.get(fish.id, 0)) + 1
	add("fish", fish.value)


## Records many catches at once ({fish id: count}): one update and one `changed`, which matters
## for offline catch-up (hundreds of catches would otherwise refresh the HUD hundreds of times).
func record_catches(counts: Dictionary, fish_by_id: Dictionary) -> void:
	var value := 0
	for id in counts:
		var n := int(counts[id])
		caught[id] = int(caught.get(id, 0)) + n
		value += n * (fish_by_id[id] as FishData).value
	amounts["fish"] = get_amount("fish") + value
	changed.emit()


func reset() -> void:
	amounts.clear()
	caught.clear()
	changed.emit()


func get_state() -> Dictionary:
	return {"amounts": amounts, "caught": caught}


func set_state(d: Dictionary) -> void:
	amounts.clear()
	caught.clear()
	var a: Dictionary = d.get("amounts", {})
	for id in a:
		if REMOVED.has(str(id)):
			continue  # a resource that no longer exists (flour went with the windmill)
		amounts[str(id)] = int(a[id])
	var c: Dictionary = d.get("caught", {})
	for id in c:
		caught[str(id)] = int(c[id])
	changed.emit()
