#ifndef W3C_BRIDGE_H
#define W3C_BRIDGE_H

/* Binds WitcherNativeBridge, registers our natives and logs one result line. Returns 0 on success, -1 on failure.
 * test_scenario ("" when none) must stay valid for the life of the process; W3C_TestScenario returns it. */
int bridge_init(const char *test_scenario);

#endif
