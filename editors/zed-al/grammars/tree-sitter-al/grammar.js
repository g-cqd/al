/**
 * Tree-sitter grammar for the `al` programming language.
 * Covers modules, policies (`draft`/`safe`/`proven`/`sealed`), structs, linear structs,
 * enums, protocols, actors, functions, `spec { requires/ensures/effects/invariant }`,
 * `*T` typed pointers, `"\(expr)"` string interpolation, raw `#"..."#` & multiline `"""..."""`
 * strings, char literals, `suite`/`test` blocks, and `@Macro` / `#comptime` syntax.
 */

module.exports = grammar({
  name: 'al',

  extras: $ => [
    /\s/,
    $.line_comment,
    $.doc_comment,
    $.block_comment,
  ],

  word: $ => $.identifier,

  conflicts: _ => [],

  rules: {
    source_file: $ => repeat($._item),

    _item: $ => choice(
      $.module_declaration,
      $.use_declaration,
      $.struct_declaration,
      $.enum_declaration,
      $.protocol_declaration,
      $.extend_declaration,
      $.actor_declaration,
      $.function_declaration,
      $.init_declaration,
      $.type_alias_declaration,
      $.suite_declaration,
      $.test_declaration,
      $.block,
      $._token,
    ),

    module_declaration: $ => prec.right(2, seq(
      'mod',
      field('name', $.module_path),
    )),

    use_declaration: $ => prec.right(2, seq(
      'use',
      field('path', $.module_path),
    )),

    module_path: $ => prec.right(seq(
      $.identifier,
      repeat(seq('.', $.identifier)),
    )),

    struct_declaration: $ => prec.right(2, seq(
      'struct',
      field('name', $.type_identifier),
      optional($.generic_params),
      optional($.conformance_list),
      field('body', $.block),
    )),

    enum_declaration: $ => prec.right(2, seq(
      'enum',
      field('name', $.type_identifier),
      optional($.generic_params),
      optional($.conformance_list),
      field('body', $.block),
    )),

    protocol_declaration: $ => prec.right(2, seq(
      'protocol',
      field('name', $.type_identifier),
      optional($.generic_params),
      optional($.conformance_list),
      field('body', $.block),
    )),

    extend_declaration: $ => prec.right(2, seq(
      'extend',
      field('target', choice($.type_identifier, $.primitive_type)),
      optional($.conformance_list),
      field('body', $.block),
    )),

    actor_declaration: $ => prec.right(2, seq(
      'actor',
      field('name', $.type_identifier),
      optional($.generic_params),
      optional($.conformance_list),
      field('body', $.block),
    )),

    function_declaration: $ => prec.right(2, seq(
      'fun',
      field('name', choice($.identifier, $.operator)),
      optional($.generic_params),
      field('parameters', $.parameter_list),
      optional(seq('throws', optional(seq('(', choice($.type_identifier, $.primitive_type), ')')))),
      optional(seq('->', field('return_type', $.type_expr))),
      optional(seq('spec', $.block)),
      optional(field('body', $.block)),
    )),

    init_declaration: $ => prec.right(2, seq(
      'init',
      field('parameters', $.parameter_list),
      optional(seq('throws', optional(seq('(', choice($.type_identifier, $.primitive_type), ')')))),
      optional(seq('spec', $.block)),
      optional(field('body', $.block)),
    )),

    type_alias_declaration: $ => prec.right(2, seq(
      choice('type', 'typealias'),
      field('name', $.type_identifier),
      '=',
      $.type_expr,
    )),

    suite_declaration: $ => prec.right(2, seq(
      'suite',
      field('name', $.string_literal),
      field('body', $.block),
    )),

    test_declaration: $ => prec.right(2, seq(
      'test',
      field('name', $.string_literal),
      field('body', $.block),
    )),

    generic_params: $ => prec(3, seq(
      '<',
      optional(choice('secret', 'untrusted', 'some', 'any')),
      choice($.type_identifier, $.primitive_type, $.identifier),
      repeat(seq(choice(',', ':'), optional(choice('secret', 'untrusted', 'some', 'any')), choice($.type_identifier, $.primitive_type, $.identifier))),
      '>',
    )),

    conformance_list: $ => prec.right(seq(
      ':',
      choice($.type_identifier, $.primitive_type),
      repeat(seq(',', choice($.type_identifier, $.primitive_type))),
    )),

    parameter_list: $ => seq(
      '(',
      repeat(choice(
        $.parameter_list,
        $._token_no_parens,
      )),
      ')',
    ),

    type_expr: $ => prec.right(choice(
      seq('secret', $.type_expr),
      seq('untrusted', $.type_expr),
      seq('some', $.type_expr),
      seq('any', $.type_expr),
      seq('*', $.type_expr),
      seq($.primitive_type, optional($.generic_params), optional('?')),
      seq($.type_identifier, optional($.generic_params), optional('?')),
      seq('[', $.type_expr, optional(seq(':', $.type_expr)), ']'),
    )),

    block: $ => seq(
      '{',
      repeat($._item),
      '}',
    ),

    policy_keyword: _ => choice('draft', 'safe', 'proven', 'sealed'),

    modifier: _ => choice(
      'pub', 'private', 'package', 'static', 'mutating', 'consuming',
      'borrowing', 'inout', 'linear', 'local', 'native', 'async', 'serialized',
      'isolated', 'nonisolated', 'concurrent', 'operator', 'prefix',
      'postfix', 'infix', 'ghost', 'packed', 'secret', 'untrusted',
      'sendable', 'threadlocal', 'const',
    ),

    _token: $ => choice(
      $._token_no_parens,
      '(', ')',
    ),

    _token_no_parens: $ => choice(
      $.raw_multiline_string,
      $.multiline_string,
      $.raw_string,
      $.string_literal,
      $.char_literal,
      $.number_literal,
      $.boolean_literal,
      $.self_keyword,
      $.control_keyword,
      $.decl_keyword,
      $.spec_keyword,
      $.effect_keyword,
      $.modifier,
      $.policy_keyword,
      $.primitive_type,
      $.macro_attribute,
      $.comptime_directive,
      $.keypath_literal,
      $.type_identifier,
      $.function_call,
      $.dot_member,
      $.identifier,
      $.operator,
      '[', ']', ',', ';', ':', '.', '?',
    ),

    control_keyword: _ => choice(
      'if', 'else', 'guard', 'for', 'while', 'switch', 'case', 'default',
      'return', 'break', 'continue', 'defer', 'do', 'try', 'throw', 'catch',
      'with', 'await', 'in', 'as', 'is', 'consume', 'on_error', 'on_err',
      'on_fault', 'where', 'any', 'some', 'yield',
    ),

    decl_keyword: _ => choice(
      'let', 'var', 'subscript', 'get', 'set', 'macro', 'associatedtype',
      'session', 'global', 'target', 'repr', 'schedule', 'export', 'wit',
      'seam', 'migrate', 'builder', 'proof', 'precedence',
    ),

    spec_keyword: _ => choice(
      'spec', 'invariant', 'requires', 'ensures', 'effects', 'axiom', 'limit', 'decreases',
      'proves', 'forall', 'exists', 'equiv', 'old', 'result', 'newValue',
    ),

    effect_keyword: _ => choice(
      'total', 'constant_time', 'no_alloc', 'no_recursion',
      'alloc', 'div', 'trap', 'throws', 'io', 'unsafe',
    ),

    primitive_type: _ => choice(
      'u1', 'u2', 'u4', 'u7', 'u8', 'u16', 'u24', 'u31', 'u32', 'u64', 'u128',
      'i8', 'i16', 'i32', 'i64', 'i128',
      'f16', 'f32', 'f64',
      'usize', 'isize', 'bool', 'char', 'void', 'never',
      'Str', 'String', 'Substring', 'StringBuilder', 'Span', 'Array', 'Dictionary',
      'Atomic', 'Mutex', 'Semaphore', 'TaskGroup', 'Sendable', 'RawAddress',
      'Simd2', 'Simd4', 'Simd16',
    ),

    boolean_literal: _ => choice('true', 'false', 'nil'),
    self_keyword: _ => choice('self', 'Self'),

    macro_attribute: _ => token(/@[A-Za-z_][A-Za-z0-9_]*/),
    comptime_directive: _ => token(/#[A-Za-z_][A-Za-z0-9_]*/),
    keypath_literal: _ => token(/\\([A-Z][A-Za-z0-9_]*)?(\.[a-z_][A-Za-z0-9_]*)+/),

    function_call: $ => prec(2, seq(
      field('function', $.identifier),
      '(',
      repeat(choice($.parameter_list, $._token_no_parens)),
      ')',
    )),

    dot_member: _ => token(seq('.', /[a-z_][A-Za-z0-9_]*/)),

    type_identifier: _ => /[A-Z][A-Za-z0-9_]*/,
    identifier: _ => /[a-z_][A-Za-z0-9_]*/,

    number_literal: _ => token(choice(
      /0x[0-9A-Fa-f_]+([ui](8|16|32|64|128)|usize|isize)?/,
      /0b[01_]+([ui](8|16|32|64|128)|usize|isize)?/,
      /0o[0-7_]+([ui](8|16|32|64|128)|usize|isize)?/,
      /[0-9][0-9_]*\.[0-9_]+([eE][+-]?[0-9_]+)?(f(16|32|64))?/,
      /[0-9][0-9_]*([eE][+-]?[0-9_]+)?([ui](8|16|32|64|128)|f(16|32|64)|usize|isize)?/,
    )),

    char_literal: _ => token(/'(\\.|[^'\\\n])'/),

    raw_multiline_string: _ => token(choice(
      seq('##"""', repeat(choice(/[^"]/, /"[^"]/, /""[^"]/, /"""[^#]/, /"""#[^#]/)), '"""##'),
      seq('#"""', repeat(choice(/[^"]/, /"[^"]/, /""[^"]/, /"""[^#]/)), '"""#'),
    )),

    multiline_string: $ => seq(
      '"""\n',
      repeat(choice(
        $.string_interpolation,
        $.escape_sequence,
        $.multiline_string_content,
      )),
      '"""',
    ),

    multiline_string_content: _ => token.immediate(prec(5, /([^"\\]|"[^"]|""[^"])+/)),

    raw_string: _ => token(prec(5, choice(
      seq('##"', repeat(choice(/[^"]/, /"[^#]/, /"#[^#]/)), '"##'),
      seq('#"', repeat(choice(/[^"]/, /"[^#]/)), '"#'),
    ))),

    string_literal: $ => seq(
      '"',
      repeat(choice(
        $.string_interpolation,
        $.escape_sequence,
        $.string_content,
      )),
      '"',
    ),

    string_content: _ => token.immediate(prec(5, /[^"\\\n]+/)),

    escape_sequence: _ => token.immediate(/\\([nrt0\\"']|u\{[0-9A-Fa-f]{1,6}\})/),

    string_interpolation: $ => seq(
      token.immediate('\\('),
      repeat(choice($.parameter_list, $._token_no_parens)),
      ')',
    ),

    operator: _ => choice(
      '<==>', '==>', '->', '=>',
      '+%', '-%', '*%', '+|', '-|', '*|', '+*', '^*',
      '<<<', '>>>', '..=', '..', '??',
      '&&', '||', '==', '!=', '<=', '>=',
      '+=', '-=', '*=', '/=', '%=', '&=', '|=', '^=', '<<=', '>>=',
      '<<', '>>',
      '+', '-', '*', '/', '%', '&', '|', '^', '~', '!', '<', '>', '=',
    ),

    doc_comment: _ => token(prec(2, /\/\/\/[^\n]*/)),
    line_comment: _ => token(prec(1, /\/\/[^\n]*/)),
    block_comment: _ => token(seq('/*', /[^*]*\*+([^/*][^*]*\*+)*/, '/')),
  },
});
