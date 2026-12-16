#pragma once
#include <os/object.h>
OS_OBJECT_DECL(xpc_object);
typedef xpc_object_t xpc_connection_t;
typedef const struct _xpc_type_s *xpc_type_t;
