class_name OpenUIParser
extends RefCounted

## Batch and streaming parser entry points for OpenUI Lang 1.0/1.1.

## Parse a full OpenUI Lang program in one pass.
static func parse(input: String, compiled_schema: Dictionary) -> OpenUITypes.ParseResult:
	var trimmed: String = OpenUIPreprocess.preprocess(input)
	if trimmed.is_empty():
		return OpenUIMaterialize.empty_result(true, compiled_schema)

	var closed_info: Dictionary = OpenUIPreprocess.auto_close(trimmed)
	var closed_text: String = closed_info["text"]
	var was_incomplete: bool = bool(closed_info["was_incomplete"])
	var raw_stmts: Array = OpenUIPreprocess.split(OpenUILexer.tokenize(closed_text))
	if raw_stmts.is_empty():
		return OpenUIMaterialize.empty_result(was_incomplete, compiled_schema)

	var stmt_map: Dictionary = {}
	for s in raw_stmts:
		var raw: OpenUITypes.RawStatement = s
		var expr: OpenUITypes.AstNode = OpenUIExpressions.parse_expression(raw.tokens)
		var stmt: OpenUITypes.Statement = OpenUIMaterialize.classify_statement(raw, expr)
		stmt_map[raw.id] = stmt

	return OpenUIMaterialize.build_result(
		stmt_map,
		stmt_map.values(),
		was_incomplete,
		stmt_map.size(),
		compiled_schema,
		trimmed
	)

## Create an incremental streaming parser for the given compiled schema.
static func create_stream_parser(compiled_schema: Dictionary) -> OpenUIStreamParser:
	return OpenUIStreamParser.new(compiled_schema)
