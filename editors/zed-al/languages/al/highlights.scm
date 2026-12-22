; Comments
(doc_comment) @comment.doc
(line_comment) @comment
(block_comment) @comment

; Strings, char literals & interpolation
(raw_multiline_string) @string
(multiline_string) @string
(multiline_string_content) @string
(raw_string) @string
(string_literal) @string
(string_content) @string
(char_literal) @string.special
(escape_sequence) @string.escape
(string_interpolation
  "\\(" @punctuation.special
  ")" @punctuation.special)

; Literals & builtins
(number_literal) @number
(boolean_literal) @boolean
(self_keyword) @variable.special

; Types & modules
(primitive_type) @type.builtin
(type_identifier) @type
(module_declaration
  name: (module_path) @namespace)
(use_declaration
  path: (module_path) @namespace)

; Declarations
(struct_declaration
  name: (type_identifier) @type)
(enum_declaration
  name: (type_identifier) @type)
(protocol_declaration
  name: (type_identifier) @type)
(actor_declaration
  name: (type_identifier) @type)
(type_alias_declaration
  name: (type_identifier) @type)

(function_declaration
  name: (identifier) @function)
(init_declaration
  "init" @constructor)
(function_call
  function: (identifier) @function)

; Macros, attributes, keypaths & members
(macro_attribute) @attribute
(comptime_directive) @keyword.directive
(keypath_literal) @property
(dot_member) @property

; Keywords & verification specs
(policy_keyword) @keyword.modifier
(modifier) @keyword.modifier
(control_keyword) @keyword.control
(decl_keyword) @keyword
(spec_keyword) @keyword.control
(effect_keyword) @type.builtin

[
  "mod"
  "use"
  "struct"
  "enum"
  "protocol"
  "extend"
  "actor"
  "fun"
  "type"
  "typealias"
  "suite"
  "test"
  "throws"
] @keyword

; Operators & punctuation
(operator) @operator

[
  "("
  ")"
  "["
  "]"
  "{"
  "}"
  "<"
  ">"
] @punctuation.bracket

[
  "."
  ","
  ":"
  ";"
  "?"
] @punctuation.delimiter
