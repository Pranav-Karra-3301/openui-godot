class_name OpenUISSEClient
extends Node
## Pure GDScript incremental Server-Sent Events (SSE) client built on Godot's HTTPClient.
## Supports non-blocking _process() polling, TLS, safe multi-byte UTF-8 chunk buffering,
## OpenAI Chat Completions / OpenUI Gateway, OpenAI Responses API, simple OpenUI SSE,
## and offline mock streaming. Zero dependencies on `lang/` or `components/`.

signal chunk_received(delta: String)
signal stream_completed(full_text: String)
signal stream_error(code: String, message: String, error_type: String)
signal state_changed(state: String)

const STATE_IDLE := "idle"
const STATE_CONNECTING := "connecting"
const STATE_STREAMING := "streaming"
const STATE_COMPLETED := "completed"
const STATE_ERROR := "error"
const STATE_CANCELLED := "cancelled"

## Direct OpenAI-compatible provider base URL presets for start_chat_completions().
const PRESET_OPENUI_GATEWAY := "https://api.thesys.dev/v1"
const PRESET_NEBIUS := "https://api.tokenfactory.nebius.com/v1"
const PRESET_OPENAI := "https://api.openai.com/v1"
const PRESET_OLLAMA := "http://localhost:11434/v1"

const _MAX_POLL_ITERATIONS_PER_FRAME := 64

## Connection timeout in seconds (0 disables).
@export var connect_timeout_sec: float = 15.0
## Idle/read timeout in seconds while waiting for response headers or mid-stream bytes (0 disables).
@export var read_timeout_sec: float = 60.0
## Maximum response body chunks read per frame to keep UI responsive.
@export var max_chunks_per_frame: int = 64
## Maximum total response body bytes accepted before aborting with size_limit (0 disables).
@export var max_response_bytes: int = 2 * 1024 * 1024
## Maximum single SSE event buffer size in bytes before aborting with size_limit (0 disables).
@export var max_event_bytes: int = 512 * 1024
## When true, merges multiple SSE deltas decoded during a single _process()/poll_once() call
## into one chunk_received(merged_delta) emission while preserving exact UTF-8, errors, and EOF.
@export var coalesce_deltas_per_poll: bool = false

var _state: String = STATE_IDLE
var _protocol: String = "auto"
var _request_id: int = 0

# HTTP transport state
var _http: HTTPClient = null
var _method: int = HTTPClient.METHOD_POST
var _host: String = ""
var _port: int = 80
var _path: String = "/"
var _use_tls: bool = false
var _request_headers: PackedStringArray = PackedStringArray()
var _request_body: PackedByteArray = PackedByteArray()
var _request_sent: bool = false
var _response_started: bool = false
var _http_status: int = 0
var _expected_body_length: int = -1
var _received_body_bytes: int = 0
var _is_error_response: bool = false
var _is_json_response: bool = false
var _error_body_bytes: PackedByteArray = PackedByteArray()
var _json_body_bytes: PackedByteArray = PackedByteArray()
var _connect_elapsed: float = 0.0
var _idle_timer: float = 0.0

# Incremental UTF-8 + SSE parser state
var _raw_byte_buffer: PackedByteArray = PackedByteArray()
var _bom_checked: bool = false
var _text_buffer: String = ""
var _event_type: String = ""
var _data_lines: PackedStringArray = PackedStringArray()
var _current_event_bytes: int = 0
var _current_event_max_bytes: int = 0
var _last_event_id: String = ""
var _accumulated_text: String = ""
var _saw_terminal_event: bool = false
var _json_parser: JSON = JSON.new()
var _coalescing_active: bool = false
var _coalesced_deltas: PackedStringArray = PackedStringArray()

# Offline mock stream state
var _mock_active: bool = false
var _mock_text: String = ""
var _mock_offset: int = 0
var _mock_chunk_size: int = 18
var _mock_interval: float = 0.025
var _mock_timer: float = 0.0


func _ready() -> void:
	set_process(is_active())


func _exit_tree() -> void:
	_close_transport()


func get_state() -> String:
	return _state


func get_accumulated_text() -> String:
	return _accumulated_text


func get_http_status() -> int:
	return _http_status


func is_active() -> bool:
	return _state == STATE_CONNECTING or _state == STATE_STREAMING


func start_post(
	url: String,
	body_dict: Dictionary,
	headers: Dictionary = {},
	protocol: String = "auto"
) -> void:
	var body_bytes := JSON.stringify(body_dict).to_utf8_buffer()
	_start_request(HTTPClient.METHOD_POST, url, body_bytes, headers, protocol)


func start_get(
	url: String,
	headers: Dictionary = {},
	protocol: String = "auto"
) -> void:
	_start_request(HTTPClient.METHOD_GET, url, PackedByteArray(), headers, protocol)


## Convenience wrapper for OpenAI-compatible Chat Completions SSE endpoints
## (OpenUI Gateway, Nebius Token Factory, OpenAI, Ollama, vLLM, etc.).
func start_chat_completions(
	base_url: String,
	api_key: String,
	model: String,
	messages: Array,
	extra_headers: Dictionary = {}
) -> void:
	var clean_base := base_url.strip_edges().rstrip("/")
	var endpoint := clean_base
	if not clean_base.is_empty() and not clean_base.ends_with("/chat/completions"):
		endpoint = clean_base + "/chat/completions"

	var headers := extra_headers.duplicate()
	var trimmed_key := api_key.strip_edges()
	if not trimmed_key.is_empty():
		var has_auth := false
		for k in headers.keys():
			if str(k).strip_edges().to_lower() == "authorization":
				has_auth = true
				break
		if not has_auth:
			headers["Authorization"] = "Bearer %s" % trimmed_key

	var body := {
		"model": model,
		"messages": messages,
		"stream": true,
	}
	start_post(endpoint, body, headers, "auto")


func start_mock_stream(
	full_text: String,
	chunk_size: int = 18,
	interval_sec: float = 0.025
) -> void:
	_reset_internal()
	_protocol = "mock"
	_mock_active = true
	_mock_text = full_text
	_mock_offset = 0
	_mock_chunk_size = maxi(1, chunk_size)
	_mock_interval = maxf(0.0, interval_sec)
	_mock_timer = 0.0
	_set_state(STATE_STREAMING)
	set_process(true)


func cancel() -> void:
	_request_id += 1
	_coalescing_active = false
	_coalesced_deltas = PackedStringArray()
	if not is_active():
		return
	_close_transport()
	_mock_active = false
	set_process(false)
	_set_state(STATE_CANCELLED)


func _process(delta: float) -> void:
	poll_once(delta)


func poll_once(delta: float = 0.016) -> void:
	if not is_active():
		set_process(false)
		return
	if _mock_active:
		_process_mock(delta)
		return
	_process_http(delta)


# ------------------------------------------------------------------------------
# Internal Setup & State Management
# ------------------------------------------------------------------------------
func _reset_internal() -> void:
	_request_id += 1
	_close_transport()
	_state = STATE_IDLE
	_mock_active = false
	_mock_text = ""
	_mock_offset = 0
	_mock_timer = 0.0
	_request_sent = false
	_response_started = false
	_http_status = 0
	_expected_body_length = -1
	_received_body_bytes = 0
	_is_error_response = false
	_is_json_response = false
	_error_body_bytes = PackedByteArray()
	_json_body_bytes = PackedByteArray()
	_connect_elapsed = 0.0
	_idle_timer = 0.0
	_raw_byte_buffer = PackedByteArray()
	_bom_checked = false
	_text_buffer = ""
	_event_type = ""
	_data_lines = PackedStringArray()
	_current_event_bytes = 0
	_current_event_max_bytes = 0
	_last_event_id = ""
	_accumulated_text = ""
	_saw_terminal_event = false
	_coalescing_active = false
	_coalesced_deltas = PackedStringArray()


func _close_transport() -> void:
	if _http != null:
		_http.close()
		_http = null


func _set_state(new_state: String) -> void:
	if _state == new_state:
		return
	_state = new_state
	state_changed.emit(_state)


func _start_request(
	method: int,
	url: String,
	body_bytes: PackedByteArray,
	headers: Dictionary,
	protocol: String
) -> void:
	_reset_internal()
	_protocol = protocol.strip_edges().to_lower()
	if _protocol.is_empty():
		_protocol = "auto"

	var parsed := _parse_url(url)
	if not parsed.get("ok", false):
		_fail_stream("invalid_url", str(parsed.get("error", "Invalid URL")), "client_error")
		return

	_method = method
	_host = str(parsed["host"])
	_port = int(parsed["port"])
	_path = str(parsed["path"])
	_use_tls = bool(parsed["use_tls"])
	_request_body = body_bytes
	_request_headers = _build_headers(headers, method == HTTPClient.METHOD_POST)

	_http = HTTPClient.new()
	_http.blocking_mode_enabled = false

	var tls_opts: TLSOptions = TLSOptions.client() if _use_tls else null
	var err := _http.connect_to_host(_host, _port, tls_opts)
	if err != OK:
		_fail_stream("connect_failed", "HTTPClient.connect_to_host failed (err=%d)" % err, "network_error")
		return

	_set_state(STATE_CONNECTING)
	set_process(true)


static func _parse_url(raw_url: String) -> Dictionary:
	var url := raw_url.strip_edges()
	if url.is_empty():
		return {"ok": false, "error": "URL cannot be empty"}

	var use_tls := false
	var rest := ""
	if url.begins_with("https://"):
		use_tls = true
		rest = url.substr(8)
	elif url.begins_with("http://"):
		use_tls = false
		rest = url.substr(7)
	else:
		return {"ok": false, "error": "URL must begin with http:// or https://"}

	var slash_idx := rest.find("/")
	var query_idx := rest.find("?")
	var split_idx := -1
	if slash_idx >= 0 and query_idx >= 0:
		split_idx = mini(slash_idx, query_idx)
	elif slash_idx >= 0:
		split_idx = slash_idx
	elif query_idx >= 0:
		split_idx = query_idx

	var authority := rest if split_idx < 0 else rest.substr(0, split_idx)
	var path := "/" if split_idx < 0 else rest.substr(split_idx)
	if path.begins_with("?"):
		path = "/" + path

	if authority.is_empty():
		return {"ok": false, "error": "URL is missing host"}

	var host := ""
	var port := 443 if use_tls else 80

	if authority.begins_with("["):
		# IPv6 bracketed host: [::1]:8787
		var close_bracket := authority.find("]")
		if close_bracket < 0:
			return {"ok": false, "error": "Malformed IPv6 host in URL"}
		host = authority.substr(1, close_bracket - 1)
		var after := authority.substr(close_bracket + 1)
		if after.begins_with(":"):
			var port_str := after.substr(1)
			if not port_str.is_valid_int():
				return {"ok": false, "error": "Invalid port in URL"}
			port = port_str.to_int()
	else:
		var colon_idx := authority.rfind(":")
		if colon_idx >= 0:
			host = authority.substr(0, colon_idx)
			var port_str := authority.substr(colon_idx + 1)
			if not port_str.is_valid_int():
				return {"ok": false, "error": "Invalid port in URL"}
			port = port_str.to_int()
		else:
			host = authority

	if host.is_empty() or port <= 0 or port > 65535:
		return {"ok": false, "error": "Invalid host or port in URL"}

	return {
		"ok": true,
		"use_tls": use_tls,
		"host": host,
		"port": port,
		"path": path,
	}


static func _build_headers(user_headers: Dictionary, is_post: bool) -> PackedStringArray:
	var out := PackedStringArray()
	var seen_lower := {}
	for k in user_headers.keys():
		var key_str := str(k).strip_edges()
		if key_str.is_empty():
			continue
		seen_lower[key_str.to_lower()] = true
		out.append("%s: %s" % [key_str, str(user_headers[k])])

	if not seen_lower.has("accept"):
		out.append("Accept: text/event-stream")
	if not seen_lower.has("cache-control"):
		out.append("Cache-Control: no-cache")
	if not seen_lower.has("user-agent"):
		out.append("User-Agent: openui-godot/1.0")
	if is_post and not seen_lower.has("content-type"):
		out.append("Content-Type: application/json; charset=utf-8")
	return out


# ------------------------------------------------------------------------------
# Offline Mock Streaming
# ------------------------------------------------------------------------------
func _process_mock(delta: float) -> void:
	var req_id := _request_id
	if _mock_text.is_empty():
		_complete_stream(req_id)
		return

	if _mock_interval <= 0.0:
		var piece := _mock_text.substr(_mock_offset, _mock_chunk_size)
		_mock_offset += piece.length()
		_emit_chunk(piece, req_id)
		if _request_id != req_id or not is_active():
			return
		if _mock_offset >= _mock_text.length():
			_complete_stream(req_id)
		return

	_mock_timer += delta
	var guard := 0
	var use_coalesce := coalesce_deltas_per_poll
	if use_coalesce:
		_coalescing_active = true
	while _mock_timer >= _mock_interval and _request_id == req_id and is_active() and guard < _MAX_POLL_ITERATIONS_PER_FRAME:
		guard += 1
		_mock_timer -= _mock_interval
		var piece := _mock_text.substr(_mock_offset, _mock_chunk_size)
		_mock_offset += piece.length()
		_emit_chunk(piece, req_id)
		if _request_id != req_id or not is_active():
			_coalescing_active = false
			return
		if _mock_offset >= _mock_text.length():
			_complete_stream(req_id)
			return
	if use_coalesce:
		_coalescing_active = false
		_flush_coalesced_deltas(req_id)


# ------------------------------------------------------------------------------
# Non-blocking HTTPClient Polling State Machine
# ------------------------------------------------------------------------------
func _process_http(delta: float) -> void:
	var req_id := _request_id
	if _http == null:
		set_process(false)
		return

	var max_iters := maxi(1, max_chunks_per_frame)
	for _i in range(max_iters):
		if _request_id != req_id or not is_active() or _http == null:
			return

		var poll_err := _http.poll()
		var status := _http.get_status()

		# Check TLS handshake failures BEFORE generic poll_err mapping so callers get tls_handshake_error.
		if status == HTTPClient.STATUS_TLS_HANDSHAKE_ERROR:
			_fail_stream("tls_handshake_error", "TLS handshake failed for '%s'" % _host, "network_error", req_id)
			return

		if poll_err != OK and poll_err != ERR_BUSY:
			if _response_started:
				if status == HTTPClient.STATUS_BODY:
					var tail := _http.read_response_body_chunk()
					if tail.size() > 0:
						if not _record_body_bytes(tail.size(), req_id):
							return
						if _is_error_response:
							_error_body_bytes.append_array(tail)
						elif _is_json_response:
							_json_body_bytes.append_array(tail)
				if _is_error_response:
					_emit_http_error(req_id)
					return
				if _expected_body_length >= 0 and _received_body_bytes >= _expected_body_length:
					_handle_body_eof(req_id)
					return
			if poll_err == ERR_CONNECTION_ERROR:
				_fail_stream("connection_error", "Connection error while talking to %s:%d" % [_host, _port], "network_error", req_id)
			elif poll_err == ERR_CANT_CONNECT:
				_fail_stream("cant_connect", "Could not connect to %s:%d" % [_host, _port], "network_error", req_id)
			elif poll_err == ERR_CANT_RESOLVE:
				_fail_stream("cant_resolve", "Could not resolve host '%s'" % _host, "network_error", req_id)
			else:
				_fail_stream("poll_error", "HTTPClient.poll failed (err=%d)" % poll_err, "network_error", req_id)
			return

		match status:
			HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING:
				_connect_elapsed += delta
				if connect_timeout_sec > 0.0 and _connect_elapsed >= connect_timeout_sec:
					_fail_stream("timeout", "Connection timed out after %.1fs" % connect_timeout_sec, "network_error", req_id)
				return

			HTTPClient.STATUS_CONNECTED:
				if not _request_sent:
					var req_err := OK
					if _method == HTTPClient.METHOD_POST:
						req_err = _http.request_raw(_method, _path, _request_headers, _request_body)
					else:
						req_err = _http.request(_method, _path, _request_headers)
					if req_err != OK:
						_fail_stream("request_failed", "HTTPClient request failed (err=%d)" % req_err, "network_error", req_id)
						return
					_request_sent = true
					_idle_timer = 0.0
					continue
				if not _response_started and _http.has_response():
					_begin_response(req_id)
					if _request_id != req_id or not is_active():
						return
				if _response_started:
					# HTTP/1.1 keep-alive (or finished chunked stream) returned to CONNECTED: body ended cleanly.
					_handle_body_eof(req_id)
					return
				return

			HTTPClient.STATUS_REQUESTING:
				_idle_timer += delta
				if read_timeout_sec > 0.0 and _idle_timer >= read_timeout_sec:
					_fail_stream("timeout", "Response timed out after %.1fs waiting for headers" % read_timeout_sec, "network_error", req_id)
				return

			HTTPClient.STATUS_BODY:
				if not _response_started:
					if not _http.has_response():
						_idle_timer += delta
						if read_timeout_sec > 0.0 and _idle_timer >= read_timeout_sec:
							_fail_stream("timeout", "Response timed out after %.1fs waiting for headers" % read_timeout_sec, "network_error", req_id)
						return
					_begin_response(req_id)
					if _request_id != req_id or not is_active():
						return

				var got_bytes := false
				var empty_probes := 0
				var drain_iters := 0
				var use_coalesce := coalesce_deltas_per_poll and not _is_error_response and not _is_json_response
				if use_coalesce:
					_coalescing_active = true
				while _request_id == req_id and is_active() and _http != null and _http.get_status() == HTTPClient.STATUS_BODY and drain_iters < max_iters:
					drain_iters += 1
					var chunk := _http.read_response_body_chunk()
					if chunk.size() > 0:
						got_bytes = true
						empty_probes = 0
						_idle_timer = 0.0
						if not _record_body_bytes(chunk.size(), req_id):
							_coalescing_active = false
							return
						if _is_error_response:
							_error_body_bytes.append_array(chunk)
						elif _is_json_response:
							_json_body_bytes.append_array(chunk)
						else:
							_on_raw_bytes(chunk, req_id)
						if _request_id != req_id or not is_active():
							_coalescing_active = false
							return
						if _expected_body_length >= 0 and _received_body_bytes >= _expected_body_length:
							_coalescing_active = false
							_flush_coalesced_deltas(req_id)
							if _request_id != req_id or not is_active():
								return
							_handle_body_eof(req_id)
							return
					else:
						if _http.get_status() != HTTPClient.STATUS_BODY:
							break
						# On chunked responses, up to 2 empty reads drain the trailing CRLF and 0\r\n\r\n terminator
						# so HTTPClient transitions cleanly to STATUS_CONNECTED before a Connection: close FIN.
						if got_bytes and empty_probes < 2:
							empty_probes += 1
							continue
						break

				if use_coalesce:
					_coalescing_active = false
					_flush_coalesced_deltas(req_id)

				if _request_id != req_id or not is_active() or _http == null:
					return
				var post_status := _http.get_status()
				if post_status == HTTPClient.STATUS_CONNECTED or post_status == HTTPClient.STATUS_DISCONNECTED:
					_handle_body_eof(req_id)
					return
				if post_status == HTTPClient.STATUS_CONNECTION_ERROR:
					if _is_error_response:
						_emit_http_error(req_id)
					elif _expected_body_length >= 0 and _received_body_bytes >= _expected_body_length:
						_handle_body_eof(req_id)
					else:
						_fail_stream("connection_error", "Connection lost while streaming from %s:%d" % [_host, _port], "network_error", req_id)
					return
				if not got_bytes:
					# No bytes arrived this frame; count idle time toward read_timeout_sec.
					_idle_timer += delta
					if read_timeout_sec > 0.0 and _idle_timer >= read_timeout_sec:
						_fail_stream("timeout", "Stream stalled for %.1fs with no data" % read_timeout_sec, "network_error", req_id)
				return

			HTTPClient.STATUS_DISCONNECTED:
				if not _response_started and _http.has_response():
					_begin_response(req_id)
					if _request_id != req_id or not is_active():
						return
				if _response_started:
					_handle_body_eof(req_id)
				elif _request_sent:
					_fail_stream("connection_closed", "Server closed connection before responding", "network_error", req_id)
				else:
					_fail_stream("disconnected", "Disconnected from host %s:%d" % [_host, _port], "network_error", req_id)
				return

			HTTPClient.STATUS_CANT_RESOLVE:
				_fail_stream("cant_resolve", "Could not resolve host '%s'" % _host, "network_error", req_id)
				return

			HTTPClient.STATUS_CANT_CONNECT:
				_fail_stream("cant_connect", "Could not connect to %s:%d" % [_host, _port], "network_error", req_id)
				return

			HTTPClient.STATUS_TLS_HANDSHAKE_ERROR:
				_fail_stream("tls_handshake_error", "TLS handshake failed for '%s'" % _host, "network_error", req_id)
				return

			HTTPClient.STATUS_CONNECTION_ERROR:
				if _is_error_response:
					_emit_http_error(req_id)
				elif _expected_body_length >= 0 and _received_body_bytes >= _expected_body_length:
					_handle_body_eof(req_id)
				else:
					_fail_stream("connection_error", "Connection lost while streaming from %s:%d" % [_host, _port], "network_error", req_id)
				return

			_:
				return


func _record_body_bytes(byte_count: int, req_id: int) -> bool:
	_received_body_bytes += byte_count
	if max_response_bytes > 0 and _received_body_bytes > max_response_bytes:
		_fail_stream("size_limit", "Response exceeded maximum size of %d bytes" % max_response_bytes, "client_error", req_id)
		return false
	return true


func _begin_response(req_id: int) -> void:
	_response_started = true
	_idle_timer = 0.0
	_http_status = _http.get_response_code()
	_expected_body_length = _http.get_response_body_length()
	var resp_headers := _http.get_response_headers_as_dictionary()
	var content_type := ""
	for hk in resp_headers.keys():
		if str(hk).to_lower() == "content-type":
			content_type = str(resp_headers[hk]).to_lower()
			break

	if _http_status < 200 or _http_status >= 300:
		_is_error_response = true
		return

	if content_type.contains("application/json") and not content_type.contains("text/event-stream"):
		_is_json_response = true

	if _request_id != req_id:
		return
	_set_state(STATE_STREAMING)


func _handle_body_eof(req_id: int) -> void:
	if _request_id != req_id or not is_active():
		return
	if _is_error_response:
		_emit_http_error(req_id)
		return
	if _expected_body_length >= 0 and _received_body_bytes < _expected_body_length:
		_fail_stream(
			"stream_truncated",
			"Response body truncated (%d of %d bytes received)" % [_received_body_bytes, _expected_body_length],
			"stream_error",
			req_id
		)
		return
	if _is_json_response:
		_handle_plain_json_response(req_id)
		return
	_flush_eof_and_complete(req_id)


func _emit_http_error(req_id: int) -> void:
	var body_text := _error_body_bytes.get_string_from_utf8().strip_edges()
	var code := "http_%d" % _http_status
	var err_type := "http_error"
	var msg := "HTTP %d error" % _http_status

	if not body_text.is_empty():
		var parsed: Variant = JSON.parse_string(body_text)
		if parsed is Dictionary:
			var d: Dictionary = parsed
			if d.has("error"):
				var err_val: Variant = d["error"]
				if err_val is Dictionary:
					var ed: Dictionary = err_val
					if ed.has("message") and ed["message"] != null:
						msg = str(ed["message"])
					if ed.has("type") and ed["type"] != null and not str(ed["type"]).is_empty():
						err_type = str(ed["type"])
					if ed.has("code") and ed["code"] != null and not str(ed["code"]).is_empty():
						code = str(ed["code"])
				elif err_val != null and not str(err_val).is_empty():
					msg = str(err_val)
			elif d.has("message") and d["message"] != null:
				msg = str(d["message"])
				if d.has("code") and d["code"] != null:
					code = str(d["code"])
		else:
			msg = body_text.substr(0, mini(body_text.length(), 400))

	_fail_stream(code, msg, err_type, req_id)


func _handle_plain_json_response(req_id: int) -> void:
	var body_text := _json_body_bytes.get_string_from_utf8().strip_edges()
	if not body_text.is_empty():
		_handle_sse_payload(body_text, "", req_id)
	if _request_id == req_id and is_active():
		_complete_stream(req_id)


# ------------------------------------------------------------------------------
# Safe UTF-8 Chunk Decoding & SSE Frame Parser
# ------------------------------------------------------------------------------
static func _utf8_complete_prefix_len(buf: PackedByteArray) -> int:
	var n := buf.size()
	if n == 0:
		return 0
	var i := n - 1
	var cont_count := 0
	while i >= 0 and cont_count < 3 and (buf[i] & 0xC0) == 0x80:
		i -= 1
		cont_count += 1
	if i < 0:
		return n
	var lead := buf[i]
	if (lead & 0x80) == 0x00:
		return n
	var expected := 1
	if (lead & 0xE0) == 0xC0:
		expected = 2
	elif (lead & 0xF0) == 0xE0:
		expected = 3
	elif (lead & 0xF8) == 0xF0:
		expected = 4
	else:
		return n
	var avail := n - i
	if avail < expected:
		return i
	return n


## Decodes UTF-8 bytes without allowing Godot's get_string_from_utf8() to eat
## a leading U+FEFF (0xEF 0xBB 0xBF) that occurred at an interior read boundary.
static func _decode_utf8_preserve_bom(bytes: PackedByteArray) -> String:
	if bytes.is_empty():
		return ""
	if bytes.size() >= 3 and bytes[0] == 0xEF and bytes[1] == 0xBB and bytes[2] == 0xBF:
		var padded := PackedByteArray([0x20])
		padded.append_array(bytes)
		return padded.get_string_from_utf8().substr(1)
	return bytes.get_string_from_utf8()


func _on_raw_bytes(chunk: PackedByteArray, req_id: int) -> void:
	if chunk.is_empty() or _request_id != req_id or not is_active():
		return
	_raw_byte_buffer.append_array(chunk)

	# Strip at most one leading UTF-8 BOM at byte 0 of the stream (WHATWG SSE spec).
	if not _bom_checked:
		if _raw_byte_buffer.size() < 3:
			if _raw_byte_buffer.size() == 1 and _raw_byte_buffer[0] == 0xEF:
				return
			if _raw_byte_buffer.size() == 2 and _raw_byte_buffer[0] == 0xEF and _raw_byte_buffer[1] == 0xBB:
				return
			_bom_checked = true
		else:
			_bom_checked = true
			if _raw_byte_buffer[0] == 0xEF and _raw_byte_buffer[1] == 0xBB and _raw_byte_buffer[2] == 0xBF:
				_raw_byte_buffer = _raw_byte_buffer.slice(3)
				if _raw_byte_buffer.is_empty():
					return

	var complete_len := _utf8_complete_prefix_len(_raw_byte_buffer)
	if complete_len <= 0:
		return
	var to_decode := _raw_byte_buffer.slice(0, complete_len)
	_raw_byte_buffer = _raw_byte_buffer.slice(complete_len)
	var decoded := _decode_utf8_preserve_bom(to_decode)
	_feed_sse_text(decoded, false, req_id)


func _flush_eof_and_complete(req_id: int) -> void:
	if _request_id != req_id or not is_active():
		return
	var had_incomplete_utf8 := _raw_byte_buffer.size() > 0
	if had_incomplete_utf8:
		_raw_byte_buffer = PackedByteArray()

	# Process any complete newline-terminated lines still buffered, without dispatching
	# an unterminated trailing event (WHATWG SSE EOF rule).
	var had_unterminated_event := _feed_sse_text("", true, req_id)
	if _request_id != req_id or not is_active():
		return

	if (had_unterminated_event or had_incomplete_utf8) and not _saw_terminal_event:
		_fail_stream("stream_truncated", "SSE stream ended with an incomplete trailing event", "stream_error", req_id)
		return

	_complete_stream(req_id)


func _feed_sse_text(text: String, is_eof: bool, req_id: int) -> bool:
	if _request_id != req_id or not is_active():
		return false

	if not text.is_empty():
		_text_buffer += text

	var work := _text_buffer
	var held_cr := false
	if not is_eof and work.ends_with("\r"):
		work = work.substr(0, work.length() - 1)
		held_cr = true

	if work.contains("\r"):
		work = work.replace("\r\n", "\n").replace("\r", "\n")

	var start := 0
	var nl := work.find("\n", start)
	while nl >= 0:
		var line := work.substr(start, nl - start)
		start = nl + 1
		if max_event_bytes > 0 and line.length() * 4 > max_event_bytes and line.to_utf8_buffer().size() > max_event_bytes:
			_fail_stream("size_limit", "SSE line exceeded maximum event size of %d bytes" % max_event_bytes, "client_error", req_id)
			return false
		_process_sse_line(line, req_id)
		if _request_id != req_id:
			return false
		if not is_active():
			_text_buffer = ""
			return false
		nl = work.find("\n", start)

	var remaining := work.substr(start)
	if is_eof:
		_text_buffer = ""
		# Per WHATWG SSE spec, an event is only dispatched on a blank line; drop any
		# trailing event lacking a terminating blank line and report truncation to caller.
		var has_unterminated := false
		if not remaining.is_empty():
			if not remaining.begins_with(":"):
				_process_sse_line(remaining, req_id)
				if _request_id != req_id or not is_active():
					return false
				if _data_lines.size() > 0 or not remaining.strip_edges().is_empty():
					has_unterminated = true
		if _data_lines.size() > 0:
			has_unterminated = true
		_data_lines = PackedStringArray()
		_event_type = ""
		_current_event_bytes = 0
		_current_event_max_bytes = 0
		return has_unterminated

	_text_buffer = remaining + ("\r" if held_cr else "")
	if max_event_bytes > 0 and _text_buffer.length() * 4 > max_event_bytes and _text_buffer.to_utf8_buffer().size() > max_event_bytes:
		_fail_stream("size_limit", "SSE line buffer exceeded maximum event size of %d bytes" % max_event_bytes, "client_error", req_id)
	return false


func _process_sse_line(line: String, req_id: int) -> void:
	if _request_id != req_id or not is_active():
		return

	if line.is_empty():
		if _data_lines.size() > 0:
			_dispatch_sse_event(req_id)
		else:
			_event_type = ""
			_current_event_bytes = 0
			_current_event_max_bytes = 0
		return

	# SSE comment line (e.g. ": keep-alive")
	if line.begins_with(":"):
		return

	var colon := line.find(":")
	var field := ""
	var value := ""
	if colon < 0:
		field = line
		value = ""
	else:
		field = line.substr(0, colon)
		value = line.substr(colon + 1)
		if value.begins_with(" "):
			value = value.substr(1)

	match field:
		"event":
			_event_type = value.strip_edges()
		"data":
			_data_lines.append(value)
			if max_event_bytes > 0:
				_current_event_max_bytes += value.length() * 4 + 1
				if _current_event_max_bytes > max_event_bytes:
					var exact_bytes := 0
					for dl in _data_lines:
						exact_bytes += dl.to_utf8_buffer().size() + 1
					_current_event_bytes = exact_bytes
					if _current_event_bytes > max_event_bytes:
						_fail_stream("size_limit", "SSE event exceeded maximum size of %d bytes" % max_event_bytes, "client_error", req_id)
						return
		"id":
			_last_event_id = value
		_:
			pass


func _dispatch_sse_event(req_id: int) -> void:
	if _request_id != req_id or not is_active():
		return
	var payload := _data_lines[0] if _data_lines.size() == 1 else "\n".join(_data_lines)
	var ev_name := _event_type
	_data_lines = PackedStringArray()
	_event_type = ""
	_current_event_bytes = 0
	_current_event_max_bytes = 0
	_handle_sse_payload(payload, ev_name, req_id)


func _handle_sse_payload(payload: String, ev_name: String = "", req_id: int = -1) -> void:
	if req_id < 0:
		req_id = _request_id
	if _request_id != req_id or not is_active():
		return

	var trimmed := payload.strip_edges()
	if trimmed.is_empty():
		return

	if trimmed == "[DONE]":
		_saw_terminal_event = true
		_complete_stream(req_id)
		return

	if _protocol == "raw":
		_emit_chunk(payload, req_id)
		return

	var parse_err := _json_parser.parse(trimmed)
	if parse_err != OK or not (_json_parser.data is Dictionary):
		# Ignore non-JSON SSE control frames cleanly.
		return

	var obj: Dictionary = _json_parser.data

	# 1. Mid-stream errors (OpenUI Gateway / OpenAI Chat / OpenAI Responses / Simple)
	if obj.has("error") and obj["error"] != null:
		var err_val: Variant = obj["error"]
		if err_val is Dictionary:
			var ed: Dictionary = err_val
			var err_type := str(ed.get("type", "stream_error"))
			if err_type.is_empty() or err_type == "<null>":
				err_type = "stream_error"
			var raw_code: Variant = ed.get("code", null)
			var code := err_type if (raw_code == null or str(raw_code).is_empty()) else str(raw_code)
			var msg := str(ed.get("message", "Stream error"))
			_fail_stream(code, msg, err_type, req_id)
			return
		elif err_val is String and not String(err_val).is_empty():
			_fail_stream("stream_error", String(err_val), "stream_error", req_id)
			return

	var obj_type := str(obj.get("type", ev_name))

	if obj_type == "error" or ev_name == "error":
		var e_msg := str(obj.get("message", "Stream error"))
		var e_code := str(obj.get("code", "stream_error"))
		var e_type := str(obj.get("error_type", "stream_error"))
		_fail_stream(e_code, e_msg, e_type, req_id)
		return

	# 2. OpenAI Chat Completions / OpenUI Gateway format
	if (_protocol == "auto" or _protocol == "openai_chat") and obj.has("choices"):
		var choices: Variant = obj["choices"]
		if choices is Array and (choices as Array).size() > 0:
			var first: Variant = (choices as Array)[0]
			if first is Dictionary:
				var cdict: Dictionary = first
				var fr: Variant = cdict.get("finish_reason", null)
				var has_finish := fr is String and not String(fr).is_empty()
				var delta_obj: Variant = cdict.get("delta", null)
				if delta_obj is Dictionary:
					var content: Variant = (delta_obj as Dictionary).get("content", null)
					if content is String and not String(content).is_empty():
						_emit_chunk(String(content), req_id)
						if _request_id != req_id or not is_active():
							return
						if has_finish:
							_saw_terminal_event = true
						return
				var msg_obj: Variant = cdict.get("message", null)
				if msg_obj is Dictionary:
					var mcontent: Variant = (msg_obj as Dictionary).get("content", null)
					if mcontent is String and not String(mcontent).is_empty():
						_emit_chunk(String(mcontent), req_id)
						if _request_id != req_id or not is_active():
							return
						if has_finish:
							_saw_terminal_event = true
						return
				if has_finish:
					_saw_terminal_event = true
		return

	# 3. OpenAI Responses API format
	if (_protocol == "auto" or _protocol == "openai_responses") and obj_type.begins_with("response."):
		if obj_type == "response.output_text.delta":
			var d_val: Variant = obj.get("delta", null)
			if d_val is String and not String(d_val).is_empty():
				_emit_chunk(String(d_val), req_id)
		elif obj_type == "response.completed":
			_saw_terminal_event = true
			_complete_stream(req_id)
		elif obj_type == "response.failed" or obj_type == "response.incomplete":
			var fail_msg := "Response stream failed"
			var fail_code := obj_type
			var resp_obj: Variant = obj.get("response", null)
			if resp_obj is Dictionary:
				var rerr: Variant = (resp_obj as Dictionary).get("error", null)
				if rerr is Dictionary:
					fail_msg = str((rerr as Dictionary).get("message", fail_msg))
					fail_code = str((rerr as Dictionary).get("code", fail_code))
			_fail_stream(fail_code, fail_msg, "response_error", req_id)
		return

	# 4. Native OpenUI backend SSE format: {"delta": "..."} / {"done": true}
	if _protocol == "auto" or _protocol == "simple":
		if obj.has("delta") and obj["delta"] is String:
			var d_str: String = obj["delta"]
			if not d_str.is_empty():
				_emit_chunk(d_str, req_id)
				if _request_id != req_id or not is_active():
					return
		elif obj.has("output_text") and obj["output_text"] is String:
			var out_str: String = obj["output_text"]
			if not out_str.is_empty():
				_emit_chunk(out_str, req_id)
				if _request_id != req_id or not is_active():
					return
		if obj.has("done") and bool(obj["done"]):
			_saw_terminal_event = true
			_complete_stream(req_id)
			return


# ------------------------------------------------------------------------------
# Signal Dispatch Helpers
# ------------------------------------------------------------------------------
func _flush_coalesced_deltas(req_id: int) -> void:
	if _coalesced_deltas.is_empty():
		return
	if _request_id != req_id or not is_active():
		_coalesced_deltas = PackedStringArray()
		return
	var merged := _coalesced_deltas[0] if _coalesced_deltas.size() == 1 else "".join(_coalesced_deltas)
	_coalesced_deltas = PackedStringArray()
	_accumulated_text += merged
	chunk_received.emit(merged)


func _emit_chunk(delta: String, req_id: int = -1) -> void:
	if req_id < 0:
		req_id = _request_id
	if _request_id != req_id or not is_active():
		return
	if _coalescing_active:
		_coalesced_deltas.append(delta)
		return
	_accumulated_text += delta
	chunk_received.emit(delta)


func _complete_stream(req_id: int = -1) -> void:
	if req_id < 0:
		req_id = _request_id
	if _request_id != req_id or not is_active():
		return
	_coalescing_active = false
	_flush_coalesced_deltas(req_id)
	if _request_id != req_id or not is_active():
		return
	var final_text := _accumulated_text
	_close_transport()
	_mock_active = false
	set_process(false)
	_set_state(STATE_COMPLETED)
	if _request_id != req_id:
		return
	stream_completed.emit(final_text)


func _fail_stream(code: String, message: String, error_type: String, req_id: int = -1) -> void:
	if req_id < 0:
		req_id = _request_id
	if _request_id != req_id:
		return
	if _state == STATE_ERROR or _state == STATE_CANCELLED or _state == STATE_COMPLETED:
		return
	_coalescing_active = false
	if is_active():
		_flush_coalesced_deltas(req_id)
	if _request_id != req_id:
		return
	if _state == STATE_ERROR or _state == STATE_CANCELLED or _state == STATE_COMPLETED:
		return
	_close_transport()
	_mock_active = false
	set_process(false)
	_set_state(STATE_ERROR)
	if _request_id != req_id:
		return
	stream_error.emit(code, message, error_type)
