-- @description Art-Net and MIDI Timecode sender for REAPER
-- @author Tuukka Aimasmäki
-- @version 1.3.0-beta-3
-- @link https://github.com/paskateknikko/ReaTC
-- @about
--   # ReaTC
--   Sync REAPER with your lighting console using Art-Net, MIDI Timecode, and OSC.
--
--   **Sources**: LTC audio, MIDI Timecode, REAPER Timeline (priority-based failover)
--   **Outputs**: Art-Net, MTC, OSC, LTC audio, Region-based LTC bake
--
--   Requires REAPER 6.32+, ReaImGui. Python 3 only for Bake LTC. Cross-platform (macOS 10.15+, Windows 10+).
--
--   [GitHub](https://github.com/paskateknikko/ReaTC)
-- @provides
--   [main] reatc.lua
--   [main] reatc_regions_to_ltc.lua
--   reatc_core.lua
--   reatc_ui.lua
--   reatc_outputs.lua
--   reatc_ltcgen.py
--   [extension darwin-arm64] reaper_reatc-arm64.dylib
--   [extension darwin64] reaper_reatc-x86_64.dylib
--   [extension win64] reaper_reatc64.dll
-- @changelog
--   ### Changed
-- 
-- - **Art-Net and OSC are sent natively by the ReaTC extension** — the C++ extension now exports a ReaScript API (`ReaTC_SetTC`, `ReaTC_SetArtNetOutput`, `ReaTC_SetOSCOutput`, `ReaTC_GetPacketCount`, `ReaTC_GetLastError`, `ReaTC_GetLastWarning`, `ReaTC_ListInterfaces`, `ReaTC_GetVersion`) and sends UDP directly from REAPER. No Python, no subprocesses, no console windows; settings changes apply on the next packet. The extension is now **required** for network output — the UI shows "ReaTC extension not loaded" without it, and warns when the extension and script versions differ
-- - **Python is only needed for Bake LTC** — the main script no longer looks for Python at startup
-- - **Interface list** shows only adapters that are up
-- 
-- ### Removed
-- 
-- - `reatc_artnet.py`, `reatc_osc.py`, `reatc_netdiscover.py` Python daemons (packet tests ported to C++: `src/extension/tests/test_packets.cpp`, run in CI)
-- 
-- ### Added
-- 
-- - **Fake-broadcast warning** — Art-Net and OSC settings warn when a destination looks like a broadcast (`x.y.z.255`) but is not the broadcast address of the bound / matching interface (e.g. `10.101.6.255` on a `/8` network), since such packets are silently dropped
-- 
-- ### Fixed
-- 
-- - **Windows: Art-Net / OSC output never started** — `cmd.exe` quote stripping mangled the daemon command line; the UI showed "Running" with 0 packets sent
-- - **Windows: Interface list empty** — network interface discovery failed for the same reason; it now runs via `reaper.ExecProcess`
-- - **Windows: Bake LTC failed** — LTC generation used the same broken quoting; now runs via `reaper.ExecProcess`, and the output folder is created with `RecursiveCreateDirectory`
-- - **Windows: slow script start and console popups** — Python detection now uses `reaper.ExecProcess` (no console window, ~50 ms instead of ~6 s), tries `python` / `py` before the Microsoft Store `python3` stub, and no longer probes Unix paths
-- - **Daemon restarts while typing** — editing an IP, port, address, Stream ID or interface restarts the daemon once, 0.75 s after the last change, instead of on every keystroke
-- - **Art-Net / OSC skipped every other frame** — packets were sent from the ~30 Hz script loop with a one-frame throttle, so at 25 fps they went out every ~60 ms (16–17 per second). The extension now sends from its own thread, one packet per frame on the frame boundary, phase-locked to the JSFX (exact sub-frame phase for the Timeline source). While paused nothing is sent (a locate while stopped sends the new frame once)
-- - **macOS: deployment target ignored** — `CMAKE_OSX_DEPLOYMENT_TARGET` was set after `project()`, so the extension required the build machine's macOS version instead of 10.15 (Intel) / 11.0 (Apple Silicon)
-- - **MTC output running at half speed** — the quarter-frame generator advanced one frame per 8-piece cycle instead of two (8 quarter-frames span 2 frames per SMPTE 12M); this v1.1.1 fix had been lost on the 1.3 branch

--- ReaTC — https://github.com/paskateknikko/ReaTC
-- Copyright (c) 2025 Tuukka Aimasmäki. MIT License — see LICENSE.
--
--- Entry point for ReaTC. Initializes submodules, attaches to JSFX gmem,
-- and runs a deferred main loop that: reads TC from gmem, polls for
-- ExtState toggle commands from the C++ extension, and feeds network output.
-- TC sources and outputs are configured in the ReaTC Timecode Converter JSFX.

local function check_reaimgui()
  if not reaper.ImGui_GetBuiltinPath then
    return false
  end
  package.path = reaper.ImGui_GetBuiltinPath() .. '/?.lua;' .. package.path
  local ok, mod = pcall(require, 'imgui')
  if not ok then return false end
  return pcall(mod, '0.10')
end

if not check_reaimgui() then
  if reaper.ReaPack_BrowsePackages then
    local choice = reaper.MB(
      'ReaImGui 0.10 or newer is required.\n\nOpen ReaPack to install or update it now?',
      'ReaTC', 4)
    if choice == 6 then
      reaper.ReaPack_BrowsePackages('cfillion ReaImGui')
    end
  else
    reaper.MB(
      'ReaImGui 0.10 or newer is required.\n\nInstall ReaPack first, then install "ReaImGui" from ReaTeam Extensions.',
      'ReaTC', 0)
  end
  return
end

local script_path

do
  local info = debug.getinfo(1, "S")
  script_path = info.source:match("@(.+[\\/])") or ""
end

local core    = dofile(script_path .. "reatc_core.lua")
local outputs = dofile(script_path .. "reatc_outputs.lua")(core)
local ui      = dofile(script_path .. "reatc_ui.lua")(core, outputs)

local function init()
  core.load_settings()

  -- Attach to JSFX shared memory
  reaper.gmem_attach("ReaTC_LTC")

  ui.init()
end

local function loop()
  if not ui.draw_ui() then
    -- Window closed — clean up
    outputs.shutdown()
    core.save_settings()
    return  -- do NOT defer again
  end

  -- Signal to JSFX that Lua script is alive
  reaper.gmem_write(core.GMEM_SCRIPT_ALIVE,
    (reaper.gmem_read(core.GMEM_SCRIPT_ALIVE) + 1) % 65536)

  -- Write TC offset to gmem for JSFX
  reaper.gmem_write(core.GMEM_TC_OFFSET_H, core.state.tc_offset_h)
  reaper.gmem_write(core.GMEM_TC_OFFSET_M, core.state.tc_offset_m)
  reaper.gmem_write(core.GMEM_TC_OFFSET_S, core.state.tc_offset_s)
  reaper.gmem_write(core.GMEM_TC_OFFSET_F, core.state.tc_offset_f)
  reaper.gmem_write(core.GMEM_TC_OFFSET_SIGN, core.state.tc_offset_negative and 1 or 0)

  -- Publish region timeline settings + region list for JSFX region mode
  core.write_region_settings_to_gmem()
  core.sync_regions_to_gmem()
  core.publish_region_name()

  -- Read active TC from JSFX via gmem
  core.update_tc_from_gmem()

  -- Poll for toggle commands from C++ extension (OSC/controller IPC)
  local s = core.state
  if reaper.GetExtState("ReaTC_CMD", "toggle_artnet") == "1" then
    reaper.DeleteExtState("ReaTC_CMD", "toggle_artnet", false)
    s.artnet_enabled = not s.artnet_enabled
    outputs.reset_artnet()
    core.save_settings()
  end
  if reaper.GetExtState("ReaTC_CMD", "toggle_osc") == "1" then
    reaper.DeleteExtState("ReaTC_CMD", "toggle_osc", false)
    s.osc_enabled = not s.osc_enabled
    outputs.reset_osc()
    core.save_settings()
  end
  -- Publish state for C++ toggleaction callback
  reaper.SetExtState("ReaTC_STATE", "artnet", s.artnet_enabled and "1" or "0", false)
  reaper.SetExtState("ReaTC_STATE", "osc",    s.osc_enabled    and "1" or "0", false)

  -- Hand TC + settings to the extension (it sends one packet per frame)
  outputs.update()

  reaper.defer(loop)
end

init()
reaper.atexit(outputs.shutdown)  -- also stop output if the script is terminated
loop()
