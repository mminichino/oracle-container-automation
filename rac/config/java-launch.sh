# Mounted into /etc/profile.d by docker-compose.yaml, so it applies to every
# `su - grid` / `su - oracle` the setup scripts run (gridSetup, cluvfy, dbca,
# srvctl, ...).
#
# On Apple Silicon the x86-64 image runs under Rosetta. Rosetta can deadlock a
# JVM (all threads stuck in futex_lock_pi) when JIT-compiled code is generated
# while the JVM is spawning/reaping child processes, which Oracle's installers
# do constantly. Running the JVM interpreted-only (-Xint) avoids JIT code and
# the deadlock; FORK avoids vfork() under translation.
#
# On a native x86-64 host none of this is needed.
case "$(cat /proc/sys/fs/binfmt_misc/rosetta 2>/dev/null; grep -c rosetta /proc/self/maps 2>/dev/null)" in
  *enabled*|*[1-9]*)
    export JAVA_TOOL_OPTIONS="-Xint -Djdk.lang.Process.launchMechanism=FORK${JAVA_TOOL_OPTIONS:+ $JAVA_TOOL_OPTIONS}"
    ;;
esac
