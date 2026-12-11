#ifndef DEMO_APP_H
#define DEMO_APP_H

#include <stdint.h>

#define DEMO_MODE_RUNNING         0U
#define DEMO_MODE_STALL           1U
#define DEMO_MODE_TRAP            2U

/* Select before building; never change the mode through the capture tool. */
#ifndef DEMO_MODE
#define DEMO_MODE                 DEMO_MODE_RUNNING
#endif

#if (DEMO_MODE != DEMO_MODE_RUNNING) && (DEMO_MODE != DEMO_MODE_STALL) && \
    (DEMO_MODE != DEMO_MODE_TRAP)
#error Unsupported DEMO_MODE
#endif

#define DEMO_STALL_ITERATION      65536U
#define DEMO_CYCLE_DELAY_US       1000U
#define DEMO_LED_TOGGLE_ITERATIONS 250U
#define DEMO_PHASE_RUNNING        1U
#define DEMO_PHASE_STALLED        2U
#define DEMO_PHASE_TRAP_PENDING   3U
#define DEMO_STALL_MARKER         0x5354414CU
#define DEMO_TRAP_MARKER          0x54524150U
#define DEMO_STATIC_COOKIE        0x5A5AA5A5U

typedef struct
{
    uint32_t mode;
    uint32_t phase;
    uint32_t iteration;
    uint32_t stallIteration;
    uint32_t marker;
} DEMO_Status_t;

extern volatile DEMO_Status_t g_demo_status;
extern volatile uint32_t g_demo_counter;
extern volatile uint32_t g_demo_samples[4];
extern volatile uint32_t * volatile g_demo_sample_ptr;

void DEMO_run(void);

#endif
