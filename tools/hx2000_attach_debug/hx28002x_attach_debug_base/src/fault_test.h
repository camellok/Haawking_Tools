#ifndef FAULT_TEST_H
#define FAULT_TEST_H

#include <stdint.h>

#define FAULT_TEST_RUNNING       0U
#define FAULT_TEST_DEAD_LOOP     1U
#define FAULT_TEST_ILLEGAL       2U

/* Change here, rebuild, and archive the matching ELF before each experiment. */
#ifndef FAULT_TEST_MODE
#define FAULT_TEST_MODE          FAULT_TEST_RUNNING
#endif

#if FAULT_TEST_MODE > FAULT_TEST_ILLEGAL
#error Unsupported FAULT_TEST_MODE
#endif

/* Keep test frames even when the IDE uses its vendor default optimization. */
#if defined(__clang__)
#define FAULT_TEST_FUNCTION __attribute__((noinline, optnone, disable_tail_calls))
#else
#define FAULT_TEST_FUNCTION __attribute__((noinline, optimize("O0", "no-optimize-sibling-calls")))
#endif

typedef struct
{
    uint32_t gpr[32];
    uint32_t mcause;
    uint32_t mepc;
    uint32_t mtval;
    uint32_t mstatus;
} FAULT_TrapFrame_t;

extern volatile uint32_t g_attach_magic;
extern volatile uint32_t g_runtime_counter;
extern volatile uint32_t g_fault_marker;
extern volatile uint32_t g_test_mode;
extern volatile uint32_t g_trap_entered;
extern volatile uint32_t g_saved_mcause;
extern volatile uint32_t g_saved_mepc;
extern volatile uint32_t g_saved_mtval;
extern volatile uint32_t g_saved_mstatus;
extern volatile uint32_t g_reset_cause_at_start;
extern volatile FAULT_TrapFrame_t g_trap_frame;

void FAULT_init(void);
void FAULT_run(void);
void faultTrapEntry(void);

#endif
