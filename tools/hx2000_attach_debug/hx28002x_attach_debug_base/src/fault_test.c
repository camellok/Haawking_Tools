/* HX280025 laboratory firmware. No debugger-side writes are needed to select a mode. */
#include "fault_test.h"
#include "driverlib.h"
#include <stddef.h>

/* These offsets are consumed by trap_capture.S. */
typedef char FAULT_CheckCauseOffset[(offsetof(FAULT_TrapFrame_t, mcause) == 128U) ? 1 : -1];
typedef char FAULT_CheckFrameSize[(sizeof(FAULT_TrapFrame_t) == 144U) ? 1 : -1];

volatile uint32_t g_attach_magic = 0xA55A5AA5U;
volatile uint32_t g_runtime_counter = 0U;
volatile uint32_t g_fault_marker = 0U;
volatile uint32_t g_test_mode = FAULT_TEST_MODE;
volatile uint32_t g_trap_entered = 0U;
volatile uint32_t g_saved_mcause = 0U;
volatile uint32_t g_saved_mepc = 0U;
volatile uint32_t g_saved_mtval = 0U;
volatile uint32_t g_saved_mstatus = 0U;
volatile uint32_t g_reset_cause_at_start = 0U;
volatile uint32_t g_fault_progress = 0U;
volatile uint32_t g_unexpected_return = 0U;
volatile FAULT_TrapFrame_t g_trap_frame;
const char g_attach_build_id[] = "hx28002x_attach_debug_base_v1";
const char * volatile g_attach_build_reference;

FAULT_TEST_FUNCTION void FAULT_init(void)
{
    uintptr_t frame = (uintptr_t)&g_trap_frame;
    uintptr_t entry = (uintptr_t)&faultTrapEntry;

    /* Volatile references retain debugger-only markers with --gc-sections. */
    g_attach_magic = 0xA55A5AA5U;
    g_test_mode = FAULT_TEST_MODE;
    g_fault_marker = 0U;
    g_unexpected_return = 0U;
    g_attach_build_reference = g_attach_build_id;

    /* Test-only ownership of mscratch; never install blindly in customer firmware. */
    __asm__ volatile ("csrci mstatus, 8\n\t"
                      "csrw mie, zero\n\t"
                      "csrw mscratch, %0\n\t"
                      "csrw mtvec, %1"
                      : : "r"(frame), "r"(entry) : "memory");
    g_fault_progress = 1U;
}

#if FAULT_TEST_MODE != FAULT_TEST_RUNNING
static FAULT_TEST_FUNCTION void triggerFault(void)
{
    g_fault_marker = 0xDEADBEEFU;
    g_fault_progress = 5U;
#if FAULT_TEST_MODE == FAULT_TEST_ILLEGAL
    /* All-zero encoding is architecturally illegal; actual trap remains a board test. */
    __asm__ volatile (".balign 4\n\t"
                      ".global fault_illegal_instruction\n"
                      "fault_illegal_instruction:\n\t"
                      ".word 0x00000000" : : : "memory");
    g_unexpected_return = 1U;
#endif
    {
        volatile uint32_t marker = 0x12345678U;
        while(1)
        {
            marker++;
        }
    }
}

static FAULT_TEST_FUNCTION void faultTestLevel3(void)
{
    volatile uint32_t localC = 0x33333333U;
    g_fault_progress = 4U;
    triggerFault();
    g_fault_marker ^= localC;
}

static FAULT_TEST_FUNCTION void faultTestLevel2(void)
{
    volatile uint32_t localB = 0x22222222U;
    g_fault_progress = 3U;
    faultTestLevel3();
    g_fault_marker ^= localB;
}

static FAULT_TEST_FUNCTION void faultTestLevel1(void)
{
    volatile uint32_t localA = 0x11111111U;
    g_fault_progress = 2U;
    faultTestLevel2();
    g_fault_marker ^= localA;
}

#endif

FAULT_TEST_FUNCTION void FAULT_run(void)
{
#if FAULT_TEST_MODE == FAULT_TEST_RUNNING
    while(1)
    {
        g_runtime_counter++;
    }
#else
    while(g_runtime_counter < 10000U)
    {
        g_runtime_counter++;
    }
    faultTestLevel1();
#endif
}
