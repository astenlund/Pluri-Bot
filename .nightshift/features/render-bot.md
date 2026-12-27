---
status: exploring
---

# Render-Bot

A new project, Render-Bot, would ship one multi-mission package for missions that change how a game produces a frame (user idea, 2026-12-13). It was first captured as RTX-Bot, limited to NVIDIA technology, and the user broadened it the same day so that it is not limited to one vendor (user direction, 2026-12-13). The package would be a multi-mission bundle in the sense of [Multi-mission packages](multi-mission-packages.md): it would carry each mission as a separate mission with its own `mission_id` and version, rather than merging them into one mission (user direction, 2026-12-13). Each mission would keep its own repository and release line, such as DLSS5-Bot for the DLSS 5 mission and the repositories that the [Reflex 2 mission](reflex2-mission.md) and [HDR mission](hdr-mission.md) drafts propose, and Render-Bot would build its package from those missions' releases (user direction, 2026-12-13).

A mission belongs in Render-Bot when it changes how the game produces a frame (user direction, 2026-12-13). The first package would include DLSS 5 and Reflex 2. HDR also belongs in Render-Bot (user direction, 2026-12-13). Missions from other vendors, such as an FSR or XeSS mission, would qualify in the same way. Content mods, which change what the game draws, such as meshes and textures, do not qualify (user direction, 2026-12-13). The [Mod configuration sibling](mod-configuration-sibling.md) draft explores general mod configuration, including conflicts between rendering mods such as DXVK and RTX Remix, so its scope overlaps Render-Bot's where those mods change how a game produces a frame.

An HDR mod can hook the swapchain through a proxy DLL whose file name another mission's tooling also needs in the game folder. The controlling agent would use the missions' research to judge where their routes conflict and where they work well together.

Because Render-Bot carries several missions in one package, it cannot ship before the engine supports multi-mission packages and can update a published bundle from the bundle's own releases. It would use that feature's combined launch, in which a research agent studies the target for each mission and the controlling agent chooses the way forward.

A package that is not limited to one vendor runs on machines where some of its missions cannot apply, such as the DLSS 5 and Reflex 2 missions on a machine with no NVIDIA GPU. Each mission that depends on specific hardware would check the machine and fail closed (user direction, 2026-12-13). Until the mission confirms that the hardware that the game would use meets the requirements for the proposed change, it would leave unchanged both the game's setup and the settings outside the game folder that the game relies on, such as a Windows setting for a display. The check would still allow the mission to restore the prior setup when its transaction rules authorize it to roll back an unfinished transaction. The engine's hardware probe cannot serve such a check for every vendor today, because it takes its GPU facts only from `nvidia-smi`, which reports only NVIDIA GPUs. The probe also keeps only the first nonblank row that a query of `nvidia-smi` returns, so it describes at most one NVIDIA GPU even on a machine with several.

## Open questions

- Does the first Render-Bot package include HDR, or does HDR join in a later release?
- How does a mission declare the hardware it needs, for example in `PROJECT.json`, and does the engine or the mission's agent run the check?
- When a mission's hardware check fails, does the combined launch skip that mission and tell the user? Who reports the changes that the mission already made to the game's setup or to the settings outside the game folder that the game relies on, so that the controlling agent can account for them when it plans the other missions' work?
- How does the hardware check identify GPUs from other vendors, and how does it tell which GPU runs a game on a machine with more than one GPU, such as a laptop with an integrated GPU beside a discrete GPU?
- How does the HDR mission check whether the display that the game would use supports HDR? The engine's hardware probe reports neither a display's HDR capability nor whether Windows has enabled HDR for that display.
- Does Render-Bot vendor the engine itself, as DLSS5-Bot does, or take the engine that its missions' releases pin, and which engine wins when those pins differ?
- When does Render-Bot publish a new package after one of its missions ships a release? [Multi-mission packages](multi-mission-packages.md) plans updates of the whole bundle from Render-Bot's own releases, and in a later slice updates of each mission on its own.
- Does Render-Bot add anything of its own beyond the bundled missions, such as shared instructions for the controlling agent about components that several missions touch?
- Does each mission's own package, such as DLSS5-Bot, stay a separate download for users who want only that mission?

Captured 2026-12-13.
