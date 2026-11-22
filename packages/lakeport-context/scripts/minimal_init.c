/*
 * Offline executable startup glue. Generated Lean C calls lean_initialize(),
 * whose stock C++ implementation initializes the whole Lean frontend. This
 * executable initializes the runtime here; generated module initializers then
 * initialize Init and only the imported offline modules.
 *
 * This C file contains no validation, querying, artifact loading or policy.
 */
void lean_initialize_runtime_module(void);
void lean_initialize(void) {
  static int initialized = 0;
  if (!initialized) {
    initialized = 1;
    lean_initialize_runtime_module();
  }
}
