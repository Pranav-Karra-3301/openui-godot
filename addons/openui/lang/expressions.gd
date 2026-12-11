class_name OpenUIExpressions
extends RefCounted

## 9-level Pratt precedence expression parser for OpenUI Lang 1.0/1.1.
## Exact parity with packages/lang-core/src/parser/expressions.ts plus depth guard (128).

const PREC_TERNARY: int = 1
const PREC_OR: int = 2
const PREC_AND: int = 3
const PREC_EQ: int = 4
const PREC_CMP: int = 5
const PREC_ADD: int = 6
const PREC_MUL: int = 7
const PREC_UNARY: int = 8
const PREC_MEMBER: int = 9

const MAX_PARSE_DEPTH: int = 128

class _ParserState extends RefCounted:
	var tokens: Array
	var pos: int = 0
	var count: int = 0
	var eof_tok: OpenUITokens.Token

	func _init(p_tokens: Array) -> void:
		tokens = p_tokens
		count = p_tokens.size()
		eof_tok = OpenUITokens.make(OpenUITokens.EOF)

	func cur() -> OpenUITokens.Token:
		return tokens[pos] if pos < count else eof_tok

	func peek_next() -> OpenUITokens.Token:
		return tokens[pos + 1] if pos + 1 < count else eof_tok

	func adv() -> OpenUITokens.Token:
		var tok: OpenUITokens.Token = cur()
		pos += 1
		return tok

	func eat(kind: int) -> void:
		if cur().t == kind:
			pos += 1

static func _get_infix_prec(t: int) -> int:
	match t:
		OpenUITokens.QUESTION:
			return PREC_TERNARY
		OpenUITokens.OR_TOK:
			return PREC_OR
		OpenUITokens.AND_TOK:
			return PREC_AND
		OpenUITokens.EQ_EQ, OpenUITokens.NOT_EQ:
			return PREC_EQ
		OpenUITokens.GREATER, OpenUITokens.LESS, OpenUITokens.GREATER_EQ, OpenUITokens.LESS_EQ:
			return PREC_CMP
		OpenUITokens.PLUS, OpenUITokens.MINUS:
			return PREC_ADD
		OpenUITokens.STAR, OpenUITokens.SLASH, OpenUITokens.PERCENT:
			return PREC_MUL
		OpenUITokens.DOT, OpenUITokens.LBRACK:
			return PREC_MEMBER
		_:
			return 0

static func parse_expression(tokens: Array) -> OpenUITypes.AstNode:
	var st := _ParserState.new(tokens)
	return _parse_expr(st, 0, 0)

static func _parse_expr(st: _ParserState, min_prec: int, depth: int) -> OpenUITypes.AstNode:
	if depth > MAX_PARSE_DEPTH:
		return OpenUITypes.make_null()
	var left: OpenUITypes.AstNode = _parse_prefix(st, depth)
	while _get_infix_prec(st.cur().t) > min_prec:
		left = _parse_infix(st, left, depth)
	return left

static func _parse_prefix(st: _ParserState, depth: int) -> OpenUITypes.AstNode:
	if depth > MAX_PARSE_DEPTH:
		st.adv()
		return OpenUITypes.make_null()
	var tok: OpenUITokens.Token = st.cur()
	var tt: int = tok.t

	if tt == OpenUITokens.STR:
		st.adv()
		return OpenUITypes.make_str(str(tok.v))
	if tt == OpenUITokens.NUM:
		st.adv()
		return OpenUITypes.make_num(tok.v)
	if tt == OpenUITokens.TRUE_TOK:
		st.adv()
		return OpenUITypes.make_bool(true)
	if tt == OpenUITokens.FALSE_TOK:
		st.adv()
		return OpenUITypes.make_bool(false)
	if tt == OpenUITokens.NULL_TOK:
		st.adv()
		return OpenUITypes.make_null()
	if tt == OpenUITokens.LBRACK:
		return _parse_arr(st, depth + 1)
	if tt == OpenUITokens.LBRACE:
		return _parse_obj(st, depth + 1)

	if tt == OpenUITokens.STATE_VAR:
		var var_name: String = str(tok.v)
		st.adv()
		if st.cur().t == OpenUITokens.EQUALS:
			st.adv()
			var assign := OpenUITypes.AstNode.new("Assign")
			assign.target = var_name
			assign.value = _parse_expr(st, 0, depth + 1)
			return assign
		return OpenUITypes.make_state_ref(var_name)

	if tt == OpenUITokens.TYPE:
		var type_name: String = str(tok.v)
		if st.peek_next().t == OpenUITokens.LPAREN and (not OpenUIBuiltins.is_builtin(type_name) or type_name == "Action"):
			return _parse_comp(st, depth + 1)
		st.adv()
		return OpenUITypes.make_ref(type_name)

	if tt == OpenUITokens.BUILTIN_CALL:
		if st.peek_next().t == OpenUITokens.LPAREN:
			var call_node: OpenUITypes.AstNode = _parse_comp(st, depth + 1)
			if call_node.k == "Comp" and not OpenUIBuiltins.is_builtin(call_node.name):
				call_node.fn = true
			return call_node
		st.adv()
		return OpenUITypes.make_ref(str(tok.v))

	if tt == OpenUITokens.IDENT:
		st.adv()
		return OpenUITypes.make_ref(str(tok.v))

	if tt == OpenUITokens.NOT_TOK:
		st.adv()
		var u := OpenUITypes.AstNode.new("UnaryOp")
		u.op = "!"
		u.operand = _parse_expr(st, PREC_UNARY, depth + 1)
		return u

	if tt == OpenUITokens.MINUS:
		st.adv()
		var u := OpenUITypes.AstNode.new("UnaryOp")
		u.op = "-"
		u.operand = _parse_expr(st, PREC_UNARY, depth + 1)
		return u

	if tt == OpenUITokens.LPAREN:
		st.adv()
		var inner: OpenUITypes.AstNode = _parse_expr(st, 0, depth + 1)
		st.eat(OpenUITokens.RPAREN)
		return inner

	st.adv()
	return OpenUITypes.make_null()

static func _parse_infix(st: _ParserState, left: OpenUITypes.AstNode, depth: int) -> OpenUITypes.AstNode:
	var tok: OpenUITokens.Token = st.cur()
	var tt: int = tok.t

	match tt:
		OpenUITokens.PLUS:
			st.adv()
			return _make_binop("+", left, _parse_expr(st, PREC_ADD, depth + 1))
		OpenUITokens.MINUS:
			st.adv()
			return _make_binop("-", left, _parse_expr(st, PREC_ADD, depth + 1))
		OpenUITokens.STAR:
			st.adv()
			return _make_binop("*", left, _parse_expr(st, PREC_MUL, depth + 1))
		OpenUITokens.SLASH:
			st.adv()
			return _make_binop("/", left, _parse_expr(st, PREC_MUL, depth + 1))
		OpenUITokens.PERCENT:
			st.adv()
			return _make_binop("%", left, _parse_expr(st, PREC_MUL, depth + 1))
		OpenUITokens.EQ_EQ:
			st.adv()
			return _make_binop("==", left, _parse_expr(st, PREC_EQ, depth + 1))
		OpenUITokens.NOT_EQ:
			st.adv()
			return _make_binop("!=", left, _parse_expr(st, PREC_EQ, depth + 1))
		OpenUITokens.GREATER:
			st.adv()
			return _make_binop(">", left, _parse_expr(st, PREC_CMP, depth + 1))
		OpenUITokens.LESS:
			st.adv()
			return _make_binop("<", left, _parse_expr(st, PREC_CMP, depth + 1))
		OpenUITokens.GREATER_EQ:
			st.adv()
			return _make_binop(">=", left, _parse_expr(st, PREC_CMP, depth + 1))
		OpenUITokens.LESS_EQ:
			st.adv()
			return _make_binop("<=", left, _parse_expr(st, PREC_CMP, depth + 1))
		OpenUITokens.AND_TOK:
			st.adv()
			return _make_binop("&&", left, _parse_expr(st, PREC_AND, depth + 1))
		OpenUITokens.OR_TOK:
			st.adv()
			return _make_binop("||", left, _parse_expr(st, PREC_OR, depth + 1))
		OpenUITokens.QUESTION:
			st.adv()
			var then_br: OpenUITypes.AstNode = _parse_expr(st, 0, depth + 1)
			st.eat(OpenUITokens.COLON)
			var else_br: OpenUITypes.AstNode = _parse_expr(st, 0, depth + 1)
			var tern := OpenUITypes.AstNode.new("Ternary")
			tern.cond = left
			tern.then_branch = then_br
			tern.else_branch = else_br
			return tern
		OpenUITokens.DOT:
			st.adv()
			var field_tok: OpenUITokens.Token = st.cur()
			var field_name: String = "?"
			if field_tok.t == OpenUITokens.IDENT or field_tok.t == OpenUITokens.TYPE or field_tok.t == OpenUITokens.STR or field_tok.t == OpenUITokens.NUM:
				st.adv()
				field_name = OpenUICoercion.to_js_string(field_tok.v)
			elif field_tok.t == OpenUITokens.STATE_VAR:
				st.adv()
				var s: String = str(field_tok.v)
				field_name = s.substr(1) if s.begins_with("$") else s
			else:
				st.adv()
			var mem := OpenUITypes.AstNode.new("Member")
			mem.obj = left
			mem.field = field_name
			return mem
		OpenUITokens.LBRACK:
			st.adv()
			var idx_expr: OpenUITypes.AstNode = _parse_expr(st, 0, depth + 1)
			st.eat(OpenUITokens.RBRACK)
			var idx_node := OpenUITypes.AstNode.new("Index")
			idx_node.obj = left
			idx_node.index = idx_expr
			return idx_node
		_:
			return left

static func _make_binop(op: String, left: OpenUITypes.AstNode, right: OpenUITypes.AstNode) -> OpenUITypes.AstNode:
	var node := OpenUITypes.AstNode.new("BinOp")
	node.op = op
	node.left = left
	node.right = right
	return node

static func _parse_comp(st: _ParserState, depth: int) -> OpenUITypes.AstNode:
	var comp_name: String = str(st.cur().v)
	st.adv()
	st.eat(OpenUITokens.LPAREN)
	var args: Array = []
	while st.cur().t != OpenUITokens.RPAREN and st.cur().t != OpenUITokens.EOF:
		args.append(_parse_expr(st, 0, depth + 1))
		if st.cur().t == OpenUITokens.COMMA:
			st.adv()
	st.eat(OpenUITokens.RPAREN)
	var node := OpenUITypes.AstNode.new("Comp")
	node.name = comp_name
	node.args = args
	return node

static func _parse_arr(st: _ParserState, depth: int) -> OpenUITypes.AstNode:
	st.adv()
	var els: Array = []
	while st.cur().t != OpenUITokens.RBRACK and st.cur().t != OpenUITokens.EOF:
		els.append(_parse_expr(st, 0, depth + 1))
		if st.cur().t == OpenUITokens.COMMA:
			st.adv()
	st.eat(OpenUITokens.RBRACK)
	var node := OpenUITypes.AstNode.new("Arr")
	node.els = els
	return node

static func _parse_obj(st: _ParserState, depth: int) -> OpenUITypes.AstNode:
	st.adv()
	var entries: Array = []
	while st.cur().t != OpenUITokens.RBRACE and st.cur().t != OpenUITokens.EOF:
		var kt: OpenUITokens.Token = st.cur()
		var key: String = "?"
		if kt.t == OpenUITokens.IDENT or kt.t == OpenUITokens.STR or kt.t == OpenUITokens.TYPE or kt.t == OpenUITokens.NUM:
			st.adv()
			key = OpenUICoercion.to_js_string(kt.v)
		elif kt.t == OpenUITokens.STATE_VAR:
			st.adv()
			var s: String = str(kt.v)
			key = s.substr(1) if s.begins_with("$") else s
		else:
			st.adv()
		st.eat(OpenUITokens.COLON)
		var val: OpenUITypes.AstNode = _parse_expr(st, 0, depth + 1)
		entries.append([key, val])
		if st.cur().t == OpenUITokens.COMMA:
			st.adv()
	st.eat(OpenUITokens.RBRACE)
	var node := OpenUITypes.AstNode.new("Obj")
	node.entries = entries
	return node
