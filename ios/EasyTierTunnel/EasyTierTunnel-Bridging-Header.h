#ifndef EASYTIER_TUNNEL_BRIDGING_HEADER_H
#define EASYTIER_TUNNEL_BRIDGING_HEADER_H

#include <TargetConditionals.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#if !TARGET_OS_SIMULATOR
#include <sys/kern_control.h>
#include <sys/sys_domain.h>
#include <net/if_utun.h>
#include "../../rust/easytier_ffi/include/easytier_ffi.h"
#endif

#endif /* EASYTIER_TUNNEL_BRIDGING_HEADER_H */
