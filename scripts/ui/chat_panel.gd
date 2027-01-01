# scripts/ui/chat_panel.gd
class_name ChatPanel
extends PanelContainer

## In-match Chat & Comms drawer extracted from game.gd. Owns the log,
## input line and All/Team scope toggle; emits message_submitted for the
## game scene to route through the host command pipeline (sanitization
## and team stamping stay game-side, as with every other command).

signal message_submitted(text: String, scope: String)
signal surrender_requested

var chat_log: RichTextLabel
var chat_input: LineEdit
var chat_scope_btn: Button
var team_only: bool = false

func _ready() -> void:
	name = "ChatPanel"
	set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	offset_left = 18.0
	offset_top = -232.0
	offset_right = 418.0
	offset_bottom = -18.0
	visible = false

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	add_child(vbox)
	var header := HBoxContainer.new()
	vbox.add_child(header)
	var lbl := Label.new()
	lbl.text = "Match Chat & Comms"
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(lbl)
	chat_scope_btn = Button.new()
	chat_scope_btn.text = "Scope: All"
	chat_scope_btn.pressed.connect(func():
		team_only = not team_only
		if is_instance_valid(chat_scope_btn):
			chat_scope_btn.text = "Scope: Team" if team_only else "Scope: All"
	)
	header.add_child(chat_scope_btn)
	var surrender_btn := Button.new()
	surrender_btn.text = "Surrender"
	surrender_btn.pressed.connect(func(): surrender_requested.emit())
	header.add_child(surrender_btn)
	var close_btn := Button.new()
	close_btn.text = "×"
	close_btn.pressed.connect(func(): visible = false)
	header.add_child(close_btn)

	chat_log = RichTextLabel.new()
	chat_log.name = "ChatLog"
	chat_log.custom_minimum_size = Vector2(380, 128)
	chat_log.scroll_following = true
	chat_log.bbcode_enabled = false
	vbox.add_child(chat_log)

	var row := HBoxContainer.new()
	vbox.add_child(row)
	chat_input = LineEdit.new()
	chat_input.name = "ChatInput"
	chat_input.placeholder_text = "Type tactical message and press Enter..."
	chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chat_input.text_submitted.connect(func(_text: String): _submit_current())
	row.add_child(chat_input)
	var send_btn := Button.new()
	send_btn.text = "Send"
	send_btn.pressed.connect(func(): _submit_current())
	row.add_child(send_btn)

func scope_string() -> String:
	return "team" if team_only else "all"

func _submit_current() -> void:
	if not is_instance_valid(chat_input):
		return
	var text := chat_input.text
	chat_input.text = ""
	message_submitted.emit(text, scope_string())

func append_line(line: String) -> void:
	if is_instance_valid(chat_log):
		chat_log.append_text(line + "\n")

func toggle() -> void:
	visible = not visible
	if visible and is_instance_valid(chat_input):
		chat_input.grab_focus()
