/// <reference types="tree-sitter-cli/dsl" />

module.exports = grammar({
  name: "lakeport",

  extras: ($) => [/[ \t\r\n]+/, $.line_comment, $.block_comment, $.doc_comment],

  word: ($) => $.identifier,

  conflicts: ($) => [
    [$.tsx_element, $.tsx_self_closing_element],
    [$.tsx_open_tag, $.tsx_self_closing_element]
  ],

  rules: {
    source_file: ($) => repeat($._item),

    _item: ($) =>
      choice(
        $.import_css_directive,
        $.import_declaration,
        $.namespace_declaration,
        $.function_declaration,
        $.type_declaration,
        $._expression
      ),

    // -----------------------------------------------------------------------
    // Comments
    // -----------------------------------------------------------------------
    doc_comment: (_) => token(seq("/--", /([^-]|-[^/])*/, "-/")),
    block_comment: (_) => token(seq("/-", /([^-]|-[^/])*/, "-/")),
    line_comment: (_) => token(seq("--", /[^\n]*/)),

    // -----------------------------------------------------------------------
    // Lakeport Directives & Lean 4 Top-Level Declarations
    // -----------------------------------------------------------------------
    import_css_directive: ($) =>
      seq(
        field("keyword", alias("import_css", $.keyword)),
        field("alias", $.identifier),
        field("path", $.string_literal)
      ),

    import_declaration: ($) =>
      seq(
        field("keyword", alias(choice("import", "open"), $.keyword)),
        field("module", $.qualified_identifier)
      ),

    namespace_declaration: ($) =>
      seq(
        field("keyword", alias(choice("namespace", "section", "end"), $.keyword)),
        optional(field("name", $.qualified_identifier))
      ),

    function_declaration: ($) =>
      seq(
        optional($.attribute_annotation),
        field(
          "keyword",
          alias(
            choice("def", "abbrev", "theorem", "lemma", "opaque", "partial", "noncomputable"),
            $.keyword
          )
        ),
        field("name", $.qualified_identifier)
      ),

    type_declaration: ($) =>
      seq(
        optional($.attribute_annotation),
        field(
          "keyword",
          alias(choice("structure", "inductive", "class", "instance", "axiom"), $.keyword)
        ),
        field("name", $.qualified_identifier)
      ),

    attribute_annotation: (_) => token(seq("@[", /[^\]]+/, "]")),

    // -----------------------------------------------------------------------
    // Expressions
    // -----------------------------------------------------------------------
    _expression: ($) =>
      choice(
        $.tw_macro,
        $.cx_macro,
        $.tsx_fragment,
        $.tsx_element,
        $.tsx_self_closing_element,
        $.interpolated_string,
        $.raw_string,
        $.string_literal,
        $.char_literal,
        $.number_literal,
        $.boolean_literal,
        $.keyword,
        $.builtin_type,
        $.parenthesized_expression,
        $.bracketed_expression,
        $.braced_expression,
        $.operator,
        $.type_identifier,
        $.identifier
      ),

    tw_macro: ($) =>
      seq(
        field("name", alias(/tw!?/, $.macro_name)),
        field("classes", $.tailwind_string)
      ),

    cx_macro: ($) =>
      seq(
        field("name", alias("cx", $.macro_name)),
        $.bracketed_expression
      ),

    parenthesized_expression: ($) => seq("(", repeat($._expression), ")"),
    bracketed_expression: ($) => seq("[", repeat($._expression), "]"),
    braced_expression: ($) => seq("{", repeat($._expression), "}"),

    // -----------------------------------------------------------------------
    // Embedded TSX / HTML / Lakeport Components
    // -----------------------------------------------------------------------
    tsx_fragment: ($) => seq("<>", repeat($._tsx_child), "</>"),

    tsx_element: ($) =>
      seq($.tsx_open_tag, repeat($._tsx_child), $.tsx_close_tag),

    tsx_open_tag: ($) =>
      seq(
        "<",
        field("name", choice($.component_tag_name, $.html_tag_name)),
        repeat($.tsx_attribute),
        ">"
      ),

    tsx_close_tag: ($) =>
      seq(
        "</",
        field("name", choice($.component_tag_name, $.html_tag_name)),
        ">"
      ),

    tsx_self_closing_element: ($) =>
      seq(
        "<",
        field("name", choice($.component_tag_name, $.html_tag_name)),
        repeat($.tsx_attribute),
        "/>"
      ),

    component_tag_name: (_) =>
      token(/[A-Z][A-Za-z0-9_']*(\.[A-Za-z_][A-Za-z0-9_']*)*/),

    html_tag_name: (_) => token(/[a-z][a-z0-9-]*/),

    tsx_attribute: ($) =>
      choice(
        $.tsx_class_attribute,
        $.tsx_event_attribute,
        $.tsx_expr_attribute,
        $.tsx_string_attribute,
        $.tsx_boolean_attribute
      ),

    tsx_class_attribute: ($) =>
      seq(
        field("name", alias(choice("class", "className"), $.attribute_name)),
        "=",
        field("value", choice($.tailwind_string, $.tsx_interpolation))
      ),

    tsx_event_attribute: ($) =>
      seq(
        field("name", $.event_attribute_name),
        "=",
        field("value", $.tsx_interpolation)
      ),

    tsx_expr_attribute: ($) =>
      seq(
        field("name", $.attribute_name),
        "=",
        field("value", $.tsx_interpolation)
      ),

    tsx_string_attribute: ($) =>
      seq(
        field("name", $.attribute_name),
        "=",
        field("value", $.string_literal)
      ),

    tsx_boolean_attribute: ($) => field("name", $.attribute_name),

    event_attribute_name: (_) => token(/on[A-Z][A-Za-z0-9_]*/),
    attribute_name: (_) => token(/[a-zA-Z_][a-zA-Z0-9_:-]*/),

    tsx_interpolation: ($) => seq("{", repeat($._expression), "}"),

    _tsx_child: ($) =>
      choice(
        $.tsx_fragment,
        $.tsx_element,
        $.tsx_self_closing_element,
        $.tsx_interpolation,
        $.html_entity,
        $.tsx_text
      ),

    html_entity: (_) => token(/&([A-Za-z][A-Za-z0-9]+|#[0-9]+|#x[0-9A-Fa-f]+);/),
    tsx_text: (_) => token(prec(-1, /[^<>{}&]+/)),

    // -----------------------------------------------------------------------
    // Tailwind String & Literals
    // -----------------------------------------------------------------------
    tailwind_string: ($) =>
      seq('"', repeat(choice($.tailwind_variant, $.tailwind_token)), '"'),

    tailwind_variant: (_) => token(/([a-z0-9-]+(\[[^\]\s"]+\])?:)+/),
    tailwind_token: (_) => token(/[^\s":]+/),

    interpolated_string: ($) =>
      seq(
        's!"',
        repeat(choice($.escape_sequence, $.tsx_interpolation, /[^"\\{]+/)),
        '"'
      ),

    raw_string: (_) => token(seq(/r#+"/, /[^"]*/, /"#+/)),

    string_literal: ($) =>
      seq('"', repeat(choice($.escape_sequence, /[^"\\]+/)), '"'),

    escape_sequence: (_) => token(/\\./),
    char_literal: (_) => token(/'(\\.|[^'\\])'/),

    number_literal: (_) =>
      token(
        choice(
          /0x[0-9a-fA-F_]+/,
          /0b[01_]+/,
          /0o[0-7_]+/,
          /[0-9][0-9_]*(\.[0-9_]+)?([eE][+-]?[0-9_]+)?/
        )
      ),

    boolean_literal: (_) => choice("true", "false"),

    keyword: (_) =>
      choice(
        "if",
        "then",
        "else",
        "match",
        "with",
        "do",
        "let",
        "have",
        "show",
        "from",
        "in",
        "where",
        "by",
        "fun",
        "return",
        "for",
        "while",
        "break",
        "continue",
        "try",
        "catch",
        "finally",
        "unless",
        "deriving",
        "extends",
        "set_option",
        "universe",
        "variable",
        "attribute",
        "export",
        "private",
        "protected",
        "local",
        "scoped",
        "mutual",
        "rec",
        "mut"
      ),

    builtin_type: (_) =>
      choice(
        "Nat",
        "Int",
        "Float",
        "Bool",
        "String",
        "Char",
        "Unit",
        "IO",
        "Option",
        "List",
        "Array",
        "Except",
        "Result",
        "Element",
        "Signal",
        "ReadSignal",
        "WriteSignal",
        "Memo",
        "Effect",
        "Resource",
        "Children",
        "ToChildren",
        "Attr",
        "Event",
        "Type",
        "Prop",
        "Sort"
      ),

    operator: (_) =>
      choice(
        "=>",
        "->",
        "<-",
        ":=",
        "|>",
        "<|",
        "++",
        "&&",
        "||",
        "==",
        "!=",
        "<=",
        ">=",
        "::",
        ":",
        ",",
        ".",
        "=",
        "+",
        "-",
        "*",
        "/",
        "%",
        "!",
        "|",
        "→",
        "←",
        "↦",
        "⇒",
        "∀",
        "∃",
        "λ",
        "⟨",
        "⟩",
        "∘"
      ),

    qualified_identifier: (_) =>
      token(/[A-Za-z_][A-Za-z0-9_']*(\.[A-Za-z_][A-Za-z0-9_']*)*/),
    type_identifier: (_) => token(/[A-Z][A-Za-z0-9_']*/),
    identifier: (_) => token(/[a-z_][A-Za-z0-9_']*/)
  }
});
