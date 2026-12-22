(struct_declaration
  "struct" @context
  name: (type_identifier) @name) @item

(enum_declaration
  "enum" @context
  name: (type_identifier) @name) @item

(protocol_declaration
  "protocol" @context
  name: (type_identifier) @name) @item

(actor_declaration
  "actor" @context
  name: (type_identifier) @name) @item

(extend_declaration
  "extend" @context
  target: (_) @name) @item

(function_declaration
  "fun" @context
  name: (_) @name) @item

(init_declaration
  "init" @name) @item

(suite_declaration
  "suite" @context
  name: (string_literal) @name) @item

(test_declaration
  "test" @context
  name: (string_literal) @name) @item
