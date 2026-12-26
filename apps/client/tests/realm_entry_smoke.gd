extends SceneTree

# AccountClient URL parsing and RealmEntry validation/layout checks that do not
# require a live realm. The full account, ticket and reconnect flow is covered
# by realm_smoke.gd through tools/realm/check.py.

const REALM_ENTRY := preload("res://bootstrap/realm_entry.tscn")


func _initialize() -> void:
	await process_frame
	var errors: Array[String] = []
	for value in ["http://127.0.0.1:8080", "https://example.com", "http://[::1]:9000/api",
			"https://realm.example.com/path"]:
		if not AccountClient.valid_base_url(value):
			errors.append("valid server address rejected: " + value)
	for value in ["", "ftp://example.com", "http://user@host", "http://host:0",
			"http://host:65536", "http://host/path with space", "ws://host"]:
		if AccountClient.valid_base_url(value):
			errors.append("invalid server address accepted: " + value)
	var client := AccountClient.new()
	root.add_child(client)
	if not client.configure("https://realm.example.com/") or client.ws_base_url() != "wss://realm.example.com":
		errors.append("HTTPS base did not map to WSS")
	if not client.configure("http://127.0.0.1:8080") or client.ws_base_url() != "ws://127.0.0.1:8080":
		errors.append("HTTP base did not map to WS")
	if client.configure("not a url") or not client.api_base.is_empty():
		errors.append("invalid configuration kept an API base")
	client.queue_free()

	for entry in [
		["night_01", true], ["ab", false], ["bad name", false], ["x".repeat(25), false],
	]:
		if RealmEntry._valid_username(entry[0]) != entry[1]:
			errors.append("username validation mismatch: " + String(entry[0]))
	for entry in [
		["月下守夜", true], ["行者-甲", true], ["a", false], ["bad!", false],
		["字".repeat(17), false],
	]:
		if RealmEntry._valid_character_name(entry[0]) != entry[1]:
			errors.append("character validation mismatch: " + String(entry[0]))
	if RealmEntry._error_text("invalid_credentials").is_empty() or RealmEntry._error_text("realm_full").is_empty() \
			or RealmEntry._error_text("invalid_body").is_empty():
		errors.append("error text mapping is missing")

	var page := REALM_ENTRY.instantiate() as RealmEntry
	root.add_child(page)
	current_scene = page
	await process_frame
	await process_frame
	var viewport := root.get_visible_rect().size
	var card_rect := page.card.get_global_rect()
	if card_rect.position.x < -0.5 or card_rect.position.y < -0.5 or card_rect.end.x > viewport.x + 0.5 or card_rect.end.y > viewport.y + 0.5:
		errors.append("entry card does not fit the viewport: %s in %s" % [card_rect, viewport])

	if page.selected_body != "male" or not page.body_male.button_pressed:
		errors.append("body selector did not default to male")
	page.body_female.button_pressed = true
	page.body_female.pressed.emit()
	if page.selected_body != "female":
		errors.append("body selector did not switch to female")
	page.body_male.button_pressed = true
	page.body_male.pressed.emit()
	if page.selected_body != "male":
		errors.append("body selector did not switch back to male")
	page.server_url.text = "ftp://example.com"
	page.username.text = "keeper_01"
	page.password.text = "nightfall1"
	page.login_button.pressed.emit()
	if page.busy or page.message_label.text.is_empty() or not page.auth_panel.visible:
		errors.append("invalid server URL did not stay on the auth panel with feedback")
	page.server_url.text = "http://127.0.0.1:1"
	page.username.text = "bad name"
	page.password.text = "nightfall1"
	page.register_button.pressed.emit()
	if page.busy or page.message_label.text.is_empty() or not page.auth_panel.visible:
		errors.append("invalid username did not stay on the auth panel with feedback")
	page.username.text = "keeper_01"
	page.password.text = "short"
	page.register_button.pressed.emit()
	if page.busy or page.message_label.text.is_empty() or not page.auth_panel.visible:
		errors.append("invalid password did not stay on the auth panel with feedback")
	page.password.text = "nightfall1"
	page.login_button.pressed.emit()
	# Windows loopback connection-refused can take a few seconds; AccountClient times out at 8 s.
	var deadline := Time.get_ticks_msec() + 12000
	while page.busy and Time.get_ticks_msec() < deadline:
		await process_frame
	if page.busy:
		errors.append("offline login did not finish")
	elif page.character_panel.visible or page.message_label.text.is_empty():
		errors.append("offline login did not report a connection error")

	if errors.is_empty():
		print("PASS realm entry validation, offline login and layout")
		quit(0)
	else:
		for message in errors:
			push_error(message)
		quit(1)
