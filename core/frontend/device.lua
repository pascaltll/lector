local isAndroid, _ = pcall(require, "android")
local lfs = require("libs/libkoreader-lfs")
local util = require("ffi/util")

local function probeDevice()
    if isAndroid then
        return require("device/android/device")
    end

    -- Lector solo se publica para Android; SDL queda para el emulador en la laptop.
    if util.loadSDL3() then
        return require("device/sdl/device")
    end

    error("Could not find hardware abstraction for this platform. If you are trying to run the emulator, please ensure SDL is installed.")
end

local dev = probeDevice()
dev:init()
return dev
