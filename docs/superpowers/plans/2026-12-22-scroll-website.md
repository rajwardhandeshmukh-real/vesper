# 3D Scroll Website Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace site/index.html with a live 3D scroll story built from the app's own flower and dragons.

**Architecture:** BloomPreview `--webexport` writes the scene (node tree, meshes, materials, textures,
dragon and flower parameters) to site/scene/. site/app.js loads it into three.js, runs the ported glow,
backdrop, dragon swim, launch particles and fire, and drives the camera and scene state from scroll.

**Tech Stack:** Swift (export), three.js r17x vendored in site/vendor (MIT), plain HTML/CSS/JS.

**Spec:** docs/superpowers/specs/2026-12-22-scroll-website-design.md

## Global Constraints
- Title "Vesper", palette 0xC2185B, 0xF8BBD0, 0x4A148C (as the hero video). Invented lyrics only.
- No trackers, no web fonts, no build step. Download link: releases/latest/download/Vesper.dmg.
- Published with Bloom/scripts/publish-site.sh (gh-pages). The repo's tests must still pass.

## Review Focus
- Phone (375×812, touch): scrolling must never be captured by the canvas; frame rate must hold.
- Scrolling backwards through every scene must restore it (petals back, flower regrown).
- Slow network: text and Download readable before the 3D arrives; a failed load leaves still pictures.
- Reduced motion: no continuous movement, scenes still change.
- Resizing / rotating mid-scroll: camera and overlays stay framed.

### Task 1: Export (Bloom/Sources/BloomCore/Scene/WebExport.swift, BloomPreview --webexport)
- [ ] Write the exporter; run it; check sizes and counts; compare one web still with a BloomPreview still.
### Task 2: Renderer (site/app.js, site/vendor)
- [ ] Load the scene; glow + backdrop shaders; bloom; dragons' swim; check against the app's still.
### Task 3: Scroll story (site/index.html, site/style.css, site/app.js)
- [ ] Seven scenes, camera path, reveal, petal fall, fire, ride view, lyric line, download and install.
### Task 4: Verify and publish
- [ ] Desktop, phone, reduced motion, no-WebGL; tests; commit; publish-site.sh; check live.
