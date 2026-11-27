// Кнопки «Скачать» ведут прямо на DMG последнего релиза. Если GitHub API недоступен,
// остаются ссылками на страницу релизов.
(function () {
  var REPO = "newerewer/lumen";
  fetch("https://api.github.com/repos/" + REPO + "/releases/latest", { headers: { Accept: "application/vnd.github+json" } })
    .then(function (r) { return r.ok ? r.json() : null; })
    .then(function (rel) {
      if (!rel || !rel.assets) return;
      var dmg = rel.assets.find(function (a) { return /\.dmg$/.test(a.name); });
      if (!dmg) return;
      var mb = (dmg.size / 1048576).toFixed(0);
      document.querySelectorAll("[data-download]").forEach(function (el) {
        el.href = dmg.browser_download_url;
      });
      document.querySelectorAll("[data-version]").forEach(function (el) {
        el.textContent = rel.tag_name + " · " + mb + " МБ";
      });
    })
    .catch(function () {});
})();
