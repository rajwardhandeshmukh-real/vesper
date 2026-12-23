// Vesper's website: the small things that don't need the 3D scene (js/story.js draws that). Without
// this the page still reads and downloads (the buttons' link always gets the newest version).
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
    sung.textContent = "";
    sung.append(letters);
    sung.classList.add("singing");
  }

  // Can this browser run the live scene (story.js) at all? If not, the page with pictures instead of
  // long empty scenes. The scene marks the page "starting" as soon as it runs.
  const root = document.documentElement;
  const pictures = () => { if (!root.classList.contains("starting")) root.classList.add("still"); };
  const story = document.querySelector('script[type="module"]');
  if (story) story.addEventListener("error", pictures);
  addEventListener("load", () => setTimeout(pictures, 1500));

  if (matchMedia("(pointer: coarse)").matches) {
    document.querySelectorAll("[data-turn]").forEach((el) => { el.textContent = "Swipe to turn the flower."; });
  }

  // Copies text; says whether it worked. The second way is for browsers that refuse the first.
  const copyText = async (text) => {
    try { await navigator.clipboard.writeText(text); return true; } catch { /* the old way, below */ }
    const box = document.createElement("textarea");
    box.value = text;
    box.setAttribute("readonly", "");
    box.style.cssText = "position: fixed; top: 0; left: 0; opacity: 0; font-size: 16px";
    document.body.append(box);
    box.select();
    let done = false;
    try { done = document.execCommand("copy"); } catch { /* no copying at all */ }
    box.remove();
    return done;
  };

  document.querySelectorAll("[data-copy]").forEach((el) => {
    const label = el.querySelector("span"), usual = label.textContent;
    let timer;
    el.hidden = false;
    el.addEventListener("click", async () => {
      label.textContent = (await copyText(el.dataset.copy)) ? "Copied" : "Press and hold the ID to copy it";
      clearTimeout(timer);
      timer = setTimeout(() => { label.textContent = usual; }, 2500);
    });
  });

  // Vesper only runs on a Mac. Anywhere else a download would be a file you can't open, so the
  // buttons send this page to your Mac instead (AirDrop, Messages, Mail…), or copy its link.
  const ua = navigator.userAgent;
  const iPad = /Macintosh/.test(ua) && navigator.maxTouchPoints > 1;
  const mac = /Macintosh|Mac OS X/.test(ua) && !/iPhone|iPad|iPod/.test(ua) && !iPad;
  if (!mac) {
    root.classList.add("elsewhere");
    const page = location.origin + location.pathname;
    const notes = [...document.querySelectorAll(".not-mac")];
    notes.forEach((el) => { el.hidden = false; });
    const say = (text) => notes.forEach((el) => { el.textContent = text; });
    const copied = () => say("Link copied. Open it on your Mac to download Vesper.");
    const copy = async () => {
      if (await copyText(page)) copied(); else say("On your Mac, open " + page.replace(/^https?:\/\//, ""));
    };
    document.querySelectorAll("[data-download]").forEach((el) => {
      el.href = page;
      el.setAttribute("role", "button");
      el.querySelector("[data-label]").textContent = "Send to your Mac";
      const arrow = el.querySelector("path");
      if (arrow) arrow.setAttribute("d", "M10 12.5V2.3m0 0L5.8 6.5M10 2.3l4.2 4.2M3.5 11v6h13v-6");
      el.addEventListener("click", async (e) => {
        e.preventDefault();
        if (!navigator.share) return copy();
        try { await navigator.share({ title: "Vesper, a flower for every song", url: page }); }
        catch (err) { if (!err || err.name !== "AbortError") copy(); }     // closing the sheet is fine
      });
      el.addEventListener("keydown", (e) => { if (e.key === " ") { e.preventDefault(); el.click(); } });
    });
  }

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
        if (mac) document.querySelectorAll("[data-download]").forEach((el) => { el.href = dmg.browser_download_url; });
      }
    })
    .catch(() => {});
})();
