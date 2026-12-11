/* Shared diagnostic-tool demonstration; not production application code. */
#include "demo_app.h"
#include "device.h"

/* Keep an inspectable call chain without changing vendor project flags. */
#if defined(__clang__)
#define DEMO_FUNCTION __attribute__((noinline, optnone, disable_tail_calls))
#elif defined(__GNUC__)
#define DEMO_FUNCTION __attribute__((noinline, optimize("O0", "no-optimize-sibling-calls")))
#else
#error This demonstration needs the vendor LLVM/GCC function attributes
#endif

volatile DEMO_Status_t g_demo_status;
volatile uint32_t g_demo_counter;
volatile uint32_t g_demo_samples[4];
volatile uint32_t * volatile g_demo_sample_ptr = &g_demo_samples[0];
static volatile uint32_t s_demo_cookie;

static DEMO_FUNCTION void demoStallLeaf(uint32_t cookie)
{
    volatile uint32_t stackCookie = cookie;

    s_demo_cookie = stackCookie;
    g_demo_status.marker = DEMO_STALL_MARKER;
    g_demo_status.phase = DEMO_PHASE_STALLED;

    /* Deliberate foreground stall: no trap replacement or saved context block. */
    while (1)
    {
        NOP;
        (void)stackCookie;
    }
}

static DEMO_FUNCTION void demoStallEntry(void)
{
    demoStallLeaf(DEMO_STATIC_COOKIE);
    __asm__ volatile ("" : : : "memory");
}

static DEMO_FUNCTION void demoTrapLeaf(uint32_t cookie)
{
    volatile uint32_t stackCookie = cookie;

    s_demo_cookie = stackCookie;
    g_demo_status.marker = DEMO_TRAP_MARKER;
    g_demo_status.phase = DEMO_PHASE_TRAP_PENDING;

    /* All-zero instruction encoding is illegal, independent of RVC support.
     * Preserve the vendor mtvec/trap entry; capture must read the real CSRs.
     */
    __asm__ volatile (".2byte 0x0000" : : : "memory");

    /* The vendor trap entry does not return. Keep an unexpected return safe. */
    while (1)
    {
        NOP;
        (void)stackCookie;
    }
}

static DEMO_FUNCTION void demoTrapEntry(void)
{
    demoTrapLeaf(DEMO_STATIC_COOKIE);
    __asm__ volatile ("" : : : "memory");
}

static DEMO_FUNCTION void demoProcessCycle(void)
{
    g_demo_counter++;
    g_demo_status.iteration = g_demo_counter;
    g_demo_samples[0] = g_demo_counter;
    g_demo_samples[1] = g_demo_counter ^ 0xA5A5A5A5U;
    g_demo_samples[2] = 0x12345678U;
    g_demo_samples[3] = 0x87654321U;

    if ((DEMO_MODE == DEMO_MODE_STALL) &&
        (g_demo_counter == DEMO_STALL_ITERATION))
    {
        demoStallEntry();
    }

    if ((DEMO_MODE == DEMO_MODE_TRAP) &&
        (g_demo_counter == DEMO_STALL_ITERATION))
    {
        demoTrapEntry();
    }

    if ((g_demo_counter % DEMO_LED_TOGGLE_ITERATIONS) == 0U)
    {
        GPIO_togglePin(DEVICE_GPIO_PIN_LED1);
    }

    /* Foreground pacing makes LED activity stop when this call chain stalls. */
    DEVICE_DELAY_US(DEMO_CYCLE_DELAY_US);
}

DEMO_FUNCTION void DEMO_run(void)
{
    Device_initGPIO();
    GPIO_setPinConfig(DEVICE_GPIO_CFG_LED1);
    GPIO_writePin(DEVICE_GPIO_PIN_LED1, 1U);
    GPIO_setPadConfig(DEVICE_GPIO_PIN_LED1, GPIO_PIN_TYPE_STD);
    GPIO_setDirectionMode(DEVICE_GPIO_PIN_LED1, GPIO_DIR_MODE_OUT);

    g_demo_counter = 0U;
    g_demo_sample_ptr = &g_demo_samples[0];
    s_demo_cookie = 0U;
    g_demo_status.mode = DEMO_MODE;
    g_demo_status.phase = DEMO_PHASE_RUNNING;
    g_demo_status.iteration = 0U;
    g_demo_status.stallIteration = DEMO_STALL_ITERATION;
    g_demo_status.marker = 0U;

    while (1)
    {
        demoProcessCycle();
    }
}
