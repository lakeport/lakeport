; Comments
(doc_comment) @comment.doc
(block_comment) @comment
(line_comment) @comment

; Lakeport Directives & Macros
(import_css_directive
  keyword: (keyword) @keyword.import
  alias: (identifier) @namespace
  path: (string_literal) @string)

(tw_macro
  name: (macro_name) @function.macro)

(cx_macro
  name: (macro_name) @function.macro)

; Lean 4 Declarations
(import_declaration
  keyword: (keyword) @keyword.import
  module: (qualified_identifier) @namespace)

(namespace_declaration
  keyword: (keyword) @keyword
  name: (qualified_identifier)? @namespace)

(function_declaration
  keyword: (keyword) @keyword.function
  name: (qualified_identifier) @function)

(type_declaration
  keyword: (keyword) @keyword.type
  name: (qualified_identifier) @type)

(attribute_annotation) @attribute

; TSX / HTML / Lakeport Components
(html_tag_name) @tag
(component_tag_name) @type

(tsx_open_tag "<" @punctuation.bracket ">" @punctuation.bracket)
(tsx_close_tag "</" @punctuation.bracket ">" @punctuation.bracket)
(tsx_self_closing_element "<" @punctuation.bracket "/>" @punctuation.bracket)
(tsx_fragment "<>" @punctuation.bracket "</>" @punctuation.bracket)

(tsx_class_attribute
  name: (attribute_name) @attribute)

(tsx_event_attribute
  name: (event_attribute_name) @property)

(tsx_expr_attribute
  name: (attribute_name) @attribute)

(tsx_string_attribute
  name: (attribute_name) @attribute)

(tsx_boolean_attribute
  name: (attribute_name) @attribute)

(tsx_interpolation
  "{" @punctuation.special
  "}" @punctuation.special)

(html_entity) @constant.character.escape

; Tailwind CSS v4 tokens
(tailwind_string) @string
(tailwind_variant) @attribute
(tailwind_token) @string.special

; Literals & Core Lean Tokens
(interpolated_string) @string
(raw_string) @string
(string_literal) @string
(escape_sequence) @string.escape
(char_literal) @string
(number_literal) @number
(boolean_literal) @boolean

(keyword) @keyword
(builtin_type) @type.builtin
(type_identifier) @type
(operator) @operator

"(" @punctuation.bracket
")" @punctuation.bracket
"[" @punctuation.bracket
"]" @punctuation.bracket
"{" @punctuation.bracket
"}" @punctuation.bracket
