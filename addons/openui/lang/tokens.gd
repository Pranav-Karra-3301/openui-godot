class_name OpenUITokens
extends RefCounted

## All 36 token types for OpenUI Lang 1.0/1.1.

const NEWLINE: int = 0
const LPAREN: int = 1        # (
const RPAREN: int = 2        # )
const LBRACK: int = 3        # [
const RBRACK: int = 4        # ]
const LBRACE: int = 5        # {
const RBRACE: int = 6        # }
const COMMA: int = 7         # ,
const COLON: int = 8         # :
const EQUALS: int = 9        # =
const TRUE_TOK: int = 10     # true
const FALSE_TOK: int = 11    # false
const NULL_TOK: int = 12     # null
const EOF: int = 13
const STR: int = 14          # string literal
const NUM: int = 15          # number literal
const IDENT: int = 16        # lowercase / _ identifier
const TYPE: int = 17         # PascalCase identifier
const STATE_VAR: int = 18    # $identifier
const DOT: int = 19          # .
const PLUS: int = 20         # +
const MINUS: int = 21        # -
const STAR: int = 22         # *
const SLASH: int = 23        # /
const PERCENT: int = 24      # %
const EQ_EQ: int = 25        # ==
const NOT_EQ: int = 26       # !=
const GREATER: int = 27      # >
const LESS: int = 28         # <
const GREATER_EQ: int = 29   # >=
const LESS_EQ: int = 30      # <=
const AND_TOK: int = 31      # &&
const OR_TOK: int = 32       # ||
const NOT_TOK: int = 33      # !
const QUESTION: int = 34     # ?
const BUILTIN_CALL: int = 35 # @identifier

class Token extends RefCounted:
	var t: int = EOF
	var v: Variant = null
	var start: int = -1

	func _init(p_t: int = EOF, p_v: Variant = null, p_start: int = -1) -> void:
		t = p_t
		v = p_v
		start = p_start

static func make(p_t: int, p_v: Variant = null, p_start: int = -1) -> Token:
	return Token.new(p_t, p_v, p_start)
