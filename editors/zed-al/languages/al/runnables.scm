(
  (suite_declaration
    name: (string_literal) @run) @_al_suite
  (#set! tag al-test)
)

(
  (test_declaration
    name: (string_literal) @run) @_al_test
  (#set! tag al-test)
)

(
  (function_declaration
    name: (identifier) @run
    (#eq? @run "main")) @_al_main
  (#set! tag al-run)
)
