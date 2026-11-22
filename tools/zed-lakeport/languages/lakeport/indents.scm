(tsx_element
  (tsx_open_tag) @indent
  (tsx_close_tag) @outdent)

(tsx_fragment
  "<>" @indent
  "</>" @outdent)

(tsx_open_tag ">" @end) @indent
(tsx_self_closing_element "/>" @end) @indent
(tsx_interpolation "}" @end) @indent
(parenthesized_expression ")" @end) @indent
(bracketed_expression "]" @end) @indent
(braced_expression "}" @end) @indent
