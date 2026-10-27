/* Same-named file-static object for offline query ambiguity regression. */
static volatile unsigned int fixture_duplicate = 0xBBU;
unsigned int fixture_other_reference(void) { return fixture_duplicate; }
