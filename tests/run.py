#!/usr/bin/env python3
"""Runs Dropsy's Lua tests on Lua 5.4 (through liblua via ctypes) and
syntax-checks every addon file. Usage: python3 tests/run.py  (from Dropsy/)."""
import ctypes, ctypes.util, glob, os, sys

here = os.path.dirname(os.path.abspath(__file__))
os.chdir(os.path.dirname(here))

lib = None
for name in ("liblua5.4.so.0", "liblua5.4.so", ctypes.util.find_library("lua5.4") or "", "lua54.dll"):
    if not name:
        continue
    try:
        lib = ctypes.CDLL(name)
        break
    except OSError:
        pass
if lib is None:
    sys.exit("liblua 5.4 not found")

lib.luaL_newstate.restype = ctypes.c_void_p
lib.luaL_openlibs.argtypes = [ctypes.c_void_p]
lib.luaL_loadstring.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
lib.luaL_loadfilex.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_char_p]
lib.lua_pcallk.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_void_p, ctypes.c_void_p]
lib.lua_tolstring.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
lib.lua_tolstring.restype = ctypes.c_char_p
lib.lua_close.argtypes = [ctypes.c_void_p]

bad = 0
for path in sorted(glob.glob("**/*.lua", recursive=True)):
    if path.startswith("tests"):
        continue
    L = lib.luaL_newstate()
    if lib.luaL_loadfilex(L, path.encode(), None) != 0:
        print("SYNTAX", lib.lua_tolstring(L, -1, None).decode())
        bad += 1
    lib.lua_close(L)
print("syntax: %s" % ("ok" if bad == 0 else "%d file(s) failed" % bad))

for test in ("tests/run_tests.lua", "tests/run_eui_tests.lua"):
    L = lib.luaL_newstate()
    lib.luaL_openlibs(L)
    code = "local ok, e = xpcall(dofile, debug.traceback, '%s') if not ok then error(e, 0) end" % test
    rc = lib.luaL_loadstring(L, code.encode()) or lib.lua_pcallk(L, 0, 0, 0, None, None)
    if rc != 0:
        print("ERROR", lib.lua_tolstring(L, -1, None).decode())
        sys.exit(1)
sys.exit(1 if bad else 0)
