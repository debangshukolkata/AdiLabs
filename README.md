# AdiLabs

A Claude Code-like coding assistant for a Windows office laptop (no admin rights, TLS inspection, no GitHub access),
powered by Gemini on Vertex AI, web UI first. It will be built by copying DebCraft/Forge and removing its
office-specific modules.

## Status
- `probes/`: access checks to run on the target laptop before the build (see `probes/README.txt`).
  Zip the folder and send it over Teams/OneDrive; the results come back as photos or the text files in
  `%LOCALAPPDATA%\AdiLabsProbe\`.
