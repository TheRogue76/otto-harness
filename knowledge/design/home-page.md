---
type: Design
title: The home page
description: "Otto's one-page site at therogue76.github.io/otto-harness: what it holds and why it is so short, how the windows in Otto's claws play, and how its pictures are made with Ridge, a made-up trail app that runs on the Mac, an iPhone, Android and Linux."
tags: [design, docs, website, branding]
status: draft
generated: { by: claude-code/claude-opus-5-6, at: 2026-12-26T13:35:00Z }
---

# What it is

One page in `site/`, plain HTML, CSS and a short script, with no build step.
`.github/workflows/pages.yml` puts it on GitHub Pages whenever something in
`site/` changes on `main`.

It introduces Otto and shows more than it says: a line of text for each
section, and pictures of real windows. It carries no numbers and no list of
features; those are in the release notes and the guides. The version in the
footer is changed by hand for a new major release.

# The windows in Otto's claws

The Mac window and the iPhone are two silent films of the same length
(`media/mac.mp4`, `media/ios.mp4`), and `clip.js` keeps the second at the time
of the first and types on Otto's face the line that causes each step. The
times in `clip.js` belong to these films, so a new take needs new ones. With
Reduce Motion on, the films stay at their first picture.

# The pictures

Every picture shows Ridge, a made-up trail guide whose scenes are drawn in
code. One app of our own on four platforms looks like one thing, holds nobody's
data and no other company's pictures, and is what Otto is mostly used for: an
agent that tries out the app it has just built. Test apps such as Calculator
looked haphazard side by side.

Its sources are in `fixtures/ridge/`: `Ridge.swift` for the Mac and the iPhone
(`build.sh`), `android/` (`build-android.sh`), and `ridge.py` for GNOME.
`film.py` films a window while Otto acts in it, by taking pictures of the
window with the dev helper's `spike screen` about 30 times a second; this
shows only the named app and Otto's own marks, and works while the window is
covered. `clips.py` makes the two films of the page from that.

The menu bar panel was pictured from the dev build, whose name "Otto Dev" was
cut to "Otto".
