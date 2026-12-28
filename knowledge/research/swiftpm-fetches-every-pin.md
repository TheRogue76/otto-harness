---
type: Platform Constraint
title: SwiftPM fetches every pinned package
description: A Linux build fetches packages that Package.swift leaves out there, because Package.resolved pins them; CI's Linux jobs take such pins out first.
tags: [linux, ci, swiftpm]
status: stable
generated: { by: claude-code/claude-opus-5-6, at: 2026-12-28T03:00:00Z }
stale_after: 2027-12-28T00:00:00Z
---

`Package.swift` names FluidAudio only on macOS, yet SwiftPM 6.4.1 fetched and
checked it out on Linux too: it fetches all that `Package.resolved` pins. The
repository is 395 MB, against 41 MB for the two that Linux uses. A package build
of 3.1.0-alpha.11 hung for 23 minutes while fetching the three.

- Without the pin, SwiftPM on Linux fetches the other two only and leaves the
  shortened file as it is.
- `scripts/fetch-packages-linux.sh` does that in the checkout of CI's Linux jobs,
  with a limit of 3 minutes and a second try, before anything is built.
- The committed file keeps the pin, which the Mac needs. Who builds on Linux from
  source fetches FluidAudio once, and sees no changed file.
- A new package that only the Mac uses has to be added to that script.
