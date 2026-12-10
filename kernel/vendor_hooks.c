// SPDX-License-Identifier: GPL-2.0
/*
 * Tracepoint definitions for the Xiaomi vendor hooks.
 *
 * Each hook header ends with <trace/define_trace.h>, which re-includes
 * the header itself to emit the DEFINE_TRACE.  Because the re-include
 * resolves through TRACE_INCLUDE_PATH/TRACE_INCLUDE_FILE, one header per
 * translation unit is required.
 */

#define CREATE_TRACE_POINTS

#include <trace/hooks/binder.h>
