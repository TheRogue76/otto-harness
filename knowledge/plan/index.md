# Plan

* [Architecture](architecture.md) - The components and processes, how a line reaches an app, how looking and acting work, guard rails, access, flows and packaging.
* [Test targets](test-targets.md) - Which apps each milestone is tested against, and the guard rails for apps holding personal data.
* [Roadmap](roadmap.md) - Milestones from spikes to a public release and beyond, with acceptance criteria and risks.
* [Release process](release-process.md) - How a version is built, signed, notarized, published to GitHub Releases and the Homebrew tap, and what a user's install looks like.
* [Otto (2.0)](otto.md) - Finishing the Mac work in flight as 1.2.0, then renaming macos-harness to Otto as 2.0.0, whose headline is Linux, complete; what changes, what keeps working, and how users move across.
* [Linux support](linux.md) - Decisions, architecture seams and stacked milestones for adding GNOME, KDE and wlroots Wayland support in Swift without breaking macOS; built, and released with 2.0.
* [Otto 3.0: the decisions](otto-3.md) - What the owner decided for 3.0 on 25 and 26 December 2026: the three-tool line API replaces the 24-tool MCP API and otto live with nothing from 2.x carried along, the old name goes, an action answers as soon as its own result is known, the live approval goes, the agents' feedback is taken in scope, a browser's tabs can be sent to an address and opened at one, and it ships as one major release; with the reasons.
* [Otto for people: the decisions](otto-for-people.md) - What the owner decided on 26 December 2026: Otto also serves a person directly, by voice or typing, with a model loop of its own powered by whatever the user picks, all of it optional beside what Otto does today, in a real app window; what is taken from Freefall and Opensky and what is not, and the order of the work.
