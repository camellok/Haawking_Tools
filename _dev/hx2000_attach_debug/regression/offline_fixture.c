/* Host-side offline-analysis fixture, never programmed into a device. */
volatile unsigned int fixture_counter = 0x11223344U;
static volatile unsigned int fixture_static_state = 0x55667788U;
struct FixtureStatus { unsigned int state; unsigned int count; };
volatile struct FixtureStatus fixture_status = { 1U, 2U };
volatile unsigned int fixture_array[4] = { 1U, 2U, 3U, 4U };
char *fixture_pointer = (char *)0x20000000U;
static volatile unsigned int fixture_duplicate = 0xAAU;
unsigned int fixture_static_reference(void) { return fixture_static_state; }
unsigned int fixture_duplicate_reference(void) { return fixture_duplicate; }
unsigned int fixture_local_reference(void)
{
    volatile unsigned int fixture_local = 3U;
    return fixture_local;
}
