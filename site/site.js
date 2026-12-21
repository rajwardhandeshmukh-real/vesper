// Vesper's website. Everything here is an extra: without it the page still reads, plays and
// downloads (the button's link always gets the newest version).
(() => {
  const reduceMotion = matchMedia("(prefers-reduced-motion: reduce)").matches;

  // The headline is sung once, letter by letter, as Vesper lights a lyric.
  const sung = document.querySelector("[data-sing]");
  if (sung && !reduceMotion) {
    const text = sung.textContent;
    sung.setAttribute("aria-label", text.replace(/\u00a0/g, " "));
    const letters = document.createElement("span");
    letters.setAttribute("aria-hidden", "true");
    let i = 0;
    // Words split only at ordinary spaces, so "every\u00a0song" stays together on one line.
    text.split(/( )/).forEach((part) => {
      if (part === " ") { letters.append(part); return; }
      if (!part) return;
      const word = document.createElement("span");
      word.className = "word";
      for (const ch of part) {
        const l = document.createElement("span");
        l.className = "letter";
        l.style.setProperty("--i", i++);
        l.textContent = ch;
        word.append(l);
      }
      letters.append(word);
    });
    sung.replaceChildren(letters);
    sung.classList.add("singing");
  }

  // The moving flower, with a way to stop it (and stopped from the start if motion is reduced).
  const video = document.querySelector(".hero-video");
  const toggle = document.querySelector(".motion");
  if (video && toggle) {
    const show = (paused) => {
      toggle.textContent = paused ? "Play the flower" : "Pause the flower";
      toggle.setAttribute("aria-pressed", String(paused));
    };
    if (reduceMotion) { video.removeAttribute("autoplay"); video.pause(); }
    show(reduceMotion);
    toggle.addEventListener("click", () => {
      if (video.paused) { video.play().catch(() => {}); show(false); }
      else { video.pause(); show(true); }
    });
  }

  // Vesper only runs on a Mac: say so to anyone visiting from something else.
  const ua = navigator.userAgent;
  const iPad = /Macintosh/.test(ua) && navigator.maxTouchPoints > 1;
  const mac = /Macintosh|Mac OS X/.test(ua) && !/iPhone|iPad|iPod/.test(ua) && !iPad;
  if (!mac) document.querySelectorAll(".not-mac").forEach((el) => { el.hidden = false; });

  // The newest release's version and size. The page already names the current one, so a failed
  // request changes nothing.
  fetch("https://api.github.com/repos/rajwardhandeshmukh-real/vesper/releases/latest", {
    headers: { Accept: "application/vnd.github+json" },
  })
    .then((r) => (r.ok ? r.json() : Promise.reject(r.status)))
    .then((release) => {
      const version = String(release.tag_name || "").replace(/^v/, "");
      const dmg = (release.assets || []).find((a) => a.name === "Vesper.dmg")
        || (release.assets || []).find((a) => /\.dmg$/.test(a.name));
      if (version) document.querySelectorAll("[data-version]").forEach((el) => { el.textContent = version; });
      if (dmg) {
        const mb = (dmg.size / 1e6).toFixed(1) + " MB";
        document.querySelectorAll("[data-size]").forEach((el) => { el.textContent = mb; });
        document.querySelectorAll("[data-download]").forEach((el) => { el.href = dmg.browser_download_url; });
      }
    })
    .catch(() => {});
})();
