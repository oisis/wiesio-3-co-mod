#ifndef W3C_NET_H
#define W3C_NET_H

#include "config.h"

/* Starts the UDP thread if relay and session are configured, otherwise logs why not. Call after bridge_init. */
void net_start(const struct w3c_config *c);

#endif
