// Cosmetic only: puts the bird back on pages of the site that are shown to you.
(() => {
  const bird = "__BIRD_PATH__";
  const isX = (d) => /^M(21\.742 21\.75|18\.244 2\.25|14\.258 10\.152)/.test(d ?? "");
  const fix = () => {
    for (const path of document.querySelectorAll("svg path")) {
      if (!isX(path.getAttribute("d"))) continue;
      const svg = path.closest("svg");
      svg.setAttribute("viewBox", "0 0 100 100");
      svg.style.color = "#1DA1F2";
      path.setAttribute("d", bird);
      path.setAttribute("fill", "#1DA1F2");
    }
  };
  new MutationObserver(fix).observe(document.documentElement, { childList: true, subtree: true });
  fix();
})();
