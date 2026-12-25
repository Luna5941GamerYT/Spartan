#ifndef Bridging_Header_h
#define Bridging_Header_h

#include <libproc.h>
#include <sys/proc_info.h>
#include <spawn.h>
#include <signal.h>

#define POSIX_SPAWN_PERSONA_FLAGS_OVERRIDE 1
extern int posix_spawnattr_set_persona_np(const posix_spawnattr_t* __restrict, uid_t, uint32_t);
extern int posix_spawnattr_set_persona_uid_np(const posix_spawnattr_t* __restrict, uid_t);
extern int posix_spawnattr_set_persona_gid_np(const posix_spawnattr_t* __restrict, gid_t);

#endif
