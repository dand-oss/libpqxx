include(CheckFunctionExists)
include(CMakeFindDependencyMacro)
# ASI: the winx cross build (Windows target from a Linux host) links only the
# ASV postgres port's libpq package and fails if it is missing; libpq::libpq
# carries pgcommon/pgport, the ports OpenSSL and the Windows system libraries.
# The osx cross build (Darwin target) does the same: FindPostgreSQL and
# pkg-config would otherwise answer with the Linux host's libpq.
# Native macOS also uses the ASV port; Windows MSVC and Linux use FindPostgreSQL.
if(APPLE OR (WIN32 AND CMAKE_CROSSCOMPILING))
    if(NOT ASV_PLAT_PORTS)
        message(FATAL_ERROR "libpqxx cross build: ASV_PLAT_PORTS is not set")
    endif()
    find_package(libpq CONFIG REQUIRED
        PATHS "${ASV_PLAT_PORTS}/postgres" NO_DEFAULT_PATH)
    get_target_property(PostgreSQL_INCLUDE_DIRS libpq::libpq
        INTERFACE_INCLUDE_DIRECTORIES)
    set(PostgreSQL_FOUND TRUE)
    message(STATUS "libpqxx: libpq ${libpq_VERSION} package ${libpq_DIR}")
endif()
if(NOT PostgreSQL_FOUND)
    # Help FindPostgreSQL locate libpq.
    # Priority: PGDIR env var > Windows I:/t/postgres/<ver> > ASV_PLAT_PORTS
    if(DEFINED ENV{PGDIR})
        set(PostgreSQL_ROOT "$ENV{PGDIR}")
    elseif(WIN32)
        # EDB zip extracts to pgsql/ subdir under the version directory
        file(GLOB _pg_dirs "I:/t/postgres/*/pgsql")
        if(NOT _pg_dirs)
            file(GLOB _pg_dirs "I:/t/postgres/*")
        endif()
        if(_pg_dirs)
            list(SORT _pg_dirs ORDER DESCENDING)
            list(GET _pg_dirs 0 PostgreSQL_ROOT)
        endif()
    endif()
    if(NOT PostgreSQL_ROOT AND ASV_PLAT_PORTS)
        set(PostgreSQL_ROOT "${ASV_PLAT_PORTS}")
    endif()

    if(POLICY CMP0074)
        cmake_policy(PUSH)
        cmake_policy(SET CMP0074 NEW)
    endif()
    find_package(PostgreSQL)
    if(POLICY CMP0074)
        cmake_policy(POP)
    endif()
endif()
if(NOT PostgreSQL_FOUND)
    find_package(PkgConfig QUIET)
    if(PkgConfig_FOUND)
        pkg_check_modules(PostgreSQL QUIET libpq)
    endif()
endif()
if(NOT PostgreSQL_FOUND)
    message(FATAL_ERROR
        "Could not find PostgreSQL/libpq.\n"
        "Set PGDIR env var or PostgreSQL_ROOT cmake var to a PostgreSQL installation.\n"
        "On Linux: install libpq-dev. On Windows: install to I:/t/postgres/<ver>/.\n"
        "Searched PostgreSQL_ROOT=${PostgreSQL_ROOT}"
    )
endif()

# Run our generated config checks.
#
# Some of these may require libpq.  Temporarily set CMAKE_REQUIRED_INCLUDES and
# CMAKE_REQUIRED_LIBRARIES so that they can find the libpq headers and binary.
set(CMAKE_REQUIRED_INCLUDES ${PostgreSQL_INCLUDE_DIRS})
if(libpq_FOUND)
    set(CMAKE_REQUIRED_LIBRARIES libpq::libpq)
else()
    set(CMAKE_REQUIRED_LIBRARIES PostgreSQL::PostgreSQL)
endif()

# However we'll skip linking; we only need that for one of the checks so we can
# save some time doing it only incidentally.
set(CMAKE_TRY_COMPILE_TARGET_TYPE STATIC_LIBRARY)

# Incorporate feature checks we generated from the config-tests directory.
include(pqxx_cxx_feature_checks)

# Now restore previous settings.
unset(CMAKE_TRY_COMPILE_TARGET_TYPE)
unset(CMAKE_REQUIRED_LIBRARIES)
unset(CMAKE_REQUIRED_INCLUDES)

# TODO: Separate linking/compile-only checks somehow.

# Check for std::stacktrace support.  We can't just generate this like other
# tests because some compilers require an extra library to support
# std::stacktrace.  We need to link as well, not just compile.
try_compile(
    PQXX_HAVE_STACKTRACE ${PROJECT_BINARY_DIR}
    SOURCES ${PROJECT_SOURCE_DIR}/config-tests/stacktrace_support.cxx
)

set(AC_CONFIG_H_IN "${PROJECT_SOURCE_DIR}/include/pqxx/internal/config.h.in")
set(CM_CONFIG_H_IN
    "${PROJECT_BINARY_DIR}/include/pqxx/internal/config_cmake.h.in"
)
set(CONFIG_H "${PROJECT_BINARY_DIR}/include/pqxx/internal/config.h")
message(STATUS "Generating configuration headers")

# First we write config_cmake.h.in based on autoconf's config.h.in.
file(WRITE "${CM_CONFIG_H_IN}" "")
file(STRINGS "${AC_CONFIG_H_IN}" lines)
foreach(line ${lines})
    string(REGEX REPLACE "^#undef" "#cmakedefine" l "${line}")
    file(APPEND "${CM_CONFIG_H_IN}" "${l}\n")
endforeach()

# Now have CMake write config.h based on that config_cmake.h.in.  This makes the
# process look as much like the autoconf one as we can.
configure_file("${CM_CONFIG_H_IN}" "${CONFIG_H}" @ONLY)

message(STATUS "Generating configuration headers - done")
