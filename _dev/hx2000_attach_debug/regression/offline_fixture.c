/* Host-side offline-analysis fixture, never programmed into a device. */
volatile unsigned int fixture_counter = 0x11223344U;
static volatile unsigned int fixture_static_state = 0x55667788U;
struct FixtureStatus { unsigned int state; unsigned int count; };
volatile struct FixtureStatus fixture_status = { 1U, 2U };
unsigned int fixture_static_reference(void) { return fixture_static_state; }
