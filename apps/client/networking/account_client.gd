class_name AccountClient
extends Node

const REQUEST_TIMEOUT_S := 8.0
const BASE_URL_RE := "^https?://(?:\\[[0-9A-Fa-f:.]+\\]|[A-Za-z0-9.-]+)(?::([0-9]{1,5}))?(/[^\\s#]*)?$"

var api_base := ""
var session_token := ""
var last_error := ""


func configure(base_url: String) -> bool:
	var value := base_url.strip_edges().trim_suffix("/")
	if not valid_base_url(value):
		api_base = ""
		return false
	api_base = value
	return true


func ws_base_url() -> String:
	if api_base.begins_with("https://"):
		return "wss://" + api_base.trim_prefix("https://")
	if api_base.begins_with("http://"):
		return "ws://" + api_base.trim_prefix("http://")
	return ""


func register(username: String, password: String) -> Dictionary:
	var result := await _request("POST", "/api/v1/accounts", {
		"username": username, "password": password,
	})
	return _adopt_session(result)


func login(username: String, password: String) -> Dictionary:
	var result := await _request("POST", "/api/v1/auth/login", {
		"username": username, "password": password,
	})
	return _adopt_session(result)


func logout() -> Dictionary:
	var result := await _request("POST", "/api/v1/auth/logout", null, session_token)
	session_token = ""
	return result


func fetch_realms() -> Dictionary:
	return await _request("GET", "/api/v1/realms")


func fetch_announcements(realm_id: String) -> Dictionary:
	return await _request("GET", "/api/v1/realms/%s/announcements" % realm_id.uri_encode())


func list_characters() -> Dictionary:
	return await _request("GET", "/api/v1/characters", null, session_token)


func create_character(character_name: String, body := "male") -> Dictionary:
	return await _request("POST", "/api/v1/characters", {"name": character_name, "body": body}, session_token)


func enter_character(character_id: String) -> Dictionary:
	return await _request("POST", "/api/v1/characters/%s/enter" % character_id.uri_encode(), null, session_token)


func _adopt_session(result: Dictionary) -> Dictionary:
	if bool(result.get("ok", false)):
		var data: Dictionary = result.get("data", {})
		var session: Variant = data.get("session", {})
		if session is Dictionary:
			session_token = str(session.get("token", ""))
	return result


func _request(method: String, path: String, body: Variant = null, token: String = "") -> Dictionary:
	if api_base.is_empty():
		return _failure("invalid_server_url", "服务器地址无效")
	var http := HTTPRequest.new()
	http.timeout = REQUEST_TIMEOUT_S
	add_child(http)
	var headers := PackedStringArray(["Accept: application/json"])
	if not token.is_empty():
		headers.append("Authorization: Bearer " + token)
	var payload := ""
	if body != null:
		headers.append("Content-Type: application/json")
		payload = JSON.stringify(body)
	var http_method := HTTPClient.METHOD_GET
	match method:
		"POST":
			http_method = HTTPClient.METHOD_POST
		"DELETE":
			http_method = HTTPClient.METHOD_DELETE
		"PUT":
			http_method = HTTPClient.METHOD_PUT
	var start_error := http.request(api_base + path, headers, http_method, payload)
	if start_error != OK:
		http.queue_free()
		return _failure("network_error", "无法连接服务器")
	var response: Array = await http.request_completed
	http.queue_free()
	if int(response[0]) != HTTPRequest.RESULT_SUCCESS:
		return _failure("network_error", "无法连接服务器")
	var status := int(response[1])
	var raw: PackedByteArray = response[3]
	var text := raw.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(text) if not text.is_empty() else null
	if status >= 200 and status < 300:
		return {
			"ok": true, "status": status,
			"data": parsed if parsed is Dictionary else {},
		}
	var code := "http_%d" % status
	var message := ""
	if parsed is Dictionary:
		var error_value: Variant = parsed.get("error", {})
		if error_value is Dictionary:
			code = str(error_value.get("code", code))
			message = str(error_value.get("message", ""))
	return _failure(code, message)


func _failure(code: String, message: String) -> Dictionary:
	last_error = code
	return {"ok": false, "code": code, "message": message}


static func valid_base_url(url: String) -> bool:
	if url.is_empty() or url.length() > 512:
		return false
	var regex := RegEx.new()
	regex.compile(BASE_URL_RE)
	var found := regex.search(url)
	if found == null:
		return false
	var port := found.get_string(1)
	return port.is_empty() or (port.to_int() > 0 and port.to_int() <= 65535)
