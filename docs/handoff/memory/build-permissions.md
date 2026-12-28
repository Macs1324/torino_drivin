---
name: build-permissions
description: What the user allowed and refused for this project - Microsoft SDK licence refused, fal credits free to use as needed, Blood only via the flake
metadata:
  type: project
---

Decided by the user on 2026-12-27:
- Do NOT accept Microsoft's licence for the MSVC runtime / Windows SDK on their behalf (no xwin). Keep the code Windows-compatible and ship a Windows build script; report the Windows build as untested unless it was really built.
- fal credits: use as much as needed (the user lifted the earlier $30 cap later on 2026-12-27). Keep a spend log and report the total.
- Blood lives only in this project's nix flake devshell, never installed globally on the NixOS system.
- No questions until the game is done, unless truly blocked; full creative freedom on unspecified things.

**Why:** the user wants a long autonomous build and gave these answers up front.
**How to apply:** log each paid fal job and its cost; never fetch Microsoft SDK files.
