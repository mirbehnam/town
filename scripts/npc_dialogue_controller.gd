class_name NpcDialogueController
extends RefCounted
## Owns the F dialogue with a villager and the numbered work commands.
## Keeps presentation and command validation out of the main scene controller.

const StoneMineSystemScript := preload("res://scripts/stone_mine_system.gd")
const INTERACT_RANGE: float = 3.2
const CLOSE_RANGE: float = 4.6

var _hud
var _base
var _mine
var _stone_mine
var _animal_manager
var _player
var _npc = null
# Co-op client: when set and it returns true, the command is forwarded to the
# host instead of executing on this (frozen replica) NPC. See net_sync.gd.
var net_command_handler: Callable


func setup(hud, base, mine, stone_mine, player, animal_manager = null) -> void:
	_hud = hud
	_base = base
	_mine = mine
	_stone_mine = stone_mine
	_animal_manager = animal_manager
	_player = player


func is_open() -> bool:
	return _npc != null


func get_npc():
	return _npc


func open(npc) -> void:
	if npc == null:
		return
	_npc = npc
	_hud.show_npc_dialogue(npc.get_npc_name(), _body(npc))
	_hud.set_prompt("")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func close() -> void:
	_npc = null
	if _hud != null:
		_hud.hide_npc_dialogue()


func try_open(player_pos: Vector3, blocked: bool) -> bool:
	if blocked:
		return false
	var npc = _base.find_near_villager(player_pos, INTERACT_RANGE)
	if npc == null:
		return false
	open(npc)
	return true


func handle_event(event: InputEvent) -> bool:
	if _npc == null:
		return false
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("store_deposit"):
		close()
		return true
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var key := (event as InputEventKey).keycode
		if key == KEY_1 or (event as InputEventKey).physical_keycode == KEY_1:
			_command(1)
			return true
		if key == KEY_2 or (event as InputEventKey).physical_keycode == KEY_2:
			_command(2)
			return true
		if key == KEY_3 or (event as InputEventKey).physical_keycode == KEY_3:
			_command(3)
			return true
		if key == KEY_4 or (event as InputEventKey).physical_keycode == KEY_4:
			_command(4)
			return true
		if key == KEY_5 or (event as InputEventKey).physical_keycode == KEY_5:
			_command(5)
			return true
	return false


func update() -> void:
	if _npc == null:
		return
	if not is_instance_valid(_npc) or _player.global_position.distance_to(_npc.global_position) > CLOSE_RANGE:
		close()


func nearby_prompt(player_pos: Vector3) -> String:
	if _npc != null:
		return ""
	if _base.find_near_villager(player_pos, INTERACT_RANGE) != null:
		return "F گفتگو و فرمان"
	return ""


func _body(npc) -> String:
	var mine_ready: bool = _mine != null and _mine.state == IronMineSystem.State.BUILT
	var stone_ready: bool = false
	if _stone_mine != null:
		stone_ready = _stone_mine.state == StoneMineSystemScript.State.BUILT
	var text: String = "وضعیت: " + npc.get_status_text() + "\n"
	text += "شیفت: " + npc.get_shift_text() + "\n\n"
	text += "۱) برو چوب قطع کن و در انبار بگذار\n"
	text += "۲) برو آهن استخراج کن و در انبار بگذار"
	if not mine_ready:
		text += "  (معدن آهن ساخته نشده)"
	text += "\n۳) برو سنگ بتراش و در انبار بگذار"
	if not stone_ready:
		text += "  (معدن سنگ ساخته نشده)"
	text += "\n۴) برگرد کنار آتش و بنشین\n"
	text += "۵) برو شکار؛ گوشت را به سردخانه ببر"
	if _animal_manager == null or _animal_manager.get_alive_count() <= 0:
		text += "  (حیوانی در دسترس نیست)"
	text += "\nF: بستن گفتگو"
	return text


func _command(choice: int) -> void:
	if _npc == null:
		return
	var npc = _npc
	if net_command_handler.is_valid():
		var command_names := {1: "wood", 2: "iron", 3: "stone", 4: "return", 5: "hunt"}
		var villagers: Array = _base.get_villagers()
		var npc_index: int = villagers.find(npc)
		if npc_index >= 0 and bool(net_command_handler.call(npc_index, String(command_names.get(choice, "")))):
			var remote_name: String = npc.get_npc_name()
			close()
			_hud.show_toast("دستور به %s داده شد" % remote_name)
			return
	var ok := false
	var error := ""
	if choice == 1:
		ok = npc.command_wood()
		error = "انبار چوب پر است یا امکان ذخیره وجود ندارد."
	elif choice == 2:
		ok = npc.command_iron()
		error = "معدن آهن آماده نیست یا انبار آهن پر است."
	elif choice == 3:
		ok = npc.command_stone()
		error = "معدن سنگ آماده نیست یا انبار سنگ پر است."
	elif choice == 4:
		npc.command_return()
		ok = true
	elif choice == 5:
		ok = npc.command_hunt()
		error = "حیوانی برای شکار در دسترس نیست."
	if ok:
		var npc_name: String = npc.get_npc_name()
		close()
		_hud.show_toast("دستور به %s داده شد" % npc_name)
	else:
		_hud.set_npc_dialogue_body("امکان انجام این دستور نیست:\n" + error + "\n\n" + _body(npc))
