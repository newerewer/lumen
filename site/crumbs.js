// Хлебные крошки показывают, где вы сейчас: на «Вопросах» — тему и открытый вопрос,
// в гайде — шаг, который на экране. Крошки закреплены под шапкой и не уезжают при прокрутке.
(function () {
  // Метка версии из адреса самого скрипта: внутренние ссылки ведут на свежие страницы, а не на кеш браузера.
  var V = ((document.currentScript && document.currentScript.src.match(/[?&]v=([0-9a-f]+)/)) || [])[1] || "";
  function u(p) { return V ? p.replace(/^(\.\/|[a-z]+\.html)/, function (m) { return m + "?v=" + V; }) : p; }
  var nav = document.querySelector(".crumbs");
  if (!nav) return;
  var CH = '<svg viewBox="0 0 16 16" width="12" height="12" aria-hidden="true"><path fill="currentColor" d="M6.22 3.22a.75.75 0 0 1 1.06 0l4.25 4.25a.75.75 0 0 1 0 1.06l-4.25 4.25a.75.75 0 0 1-1.06-1.06L9.94 8 6.22 4.28a.75.75 0 0 1 0-1.06Z"/></svg>';
  var page = nav.getAttribute("data-page"), pageHref = page === "Гайд" ? "guide.html" : "faq.html";

  function esc(s) { return s.replace(/[&<>"]/g, function (c) { return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]; }); }
  function clean(s) { return (s || "").replace(/^[^\wА-Яа-яЁё«]+/, "").replace(/^\d+\s*/, "").trim(); }

  function render(extra) {
    var parts = ['<a href="' + u("./") + '">Главная</a>'];
    if (extra.length) parts.push('<a href="' + u(pageHref) + '">' + page + "</a>");
    else parts.push('<span aria-current="page">' + page + "</span>");
    extra.forEach(function (e, i) {
      var last = i === extra.length - 1;
      parts.push(last ? '<span aria-current="page">' + esc(e.text) + "</span>" : '<a href="' + e.href + '">' + esc(e.text) + "</a>");
    });
    nav.innerHTML = parts.join(CH);
  }

  if (page === "Вопросы") {
    function current() {
      var open = document.querySelector("details[open][id]");
      if (!open) { render([]); return; }
      var group = open.closest("[data-group]"), h = group && group.querySelector("h2");
      var extra = [];
      if (h) extra.push({ text: clean(h.textContent), href: "#" + (group.id || open.id) });
      extra.push({ text: clean(open.querySelector("summary").textContent), href: "#" + open.id });
      render(extra);
    }
    document.addEventListener("toggle", current, true);
    window.addEventListener("hashchange", function () { setTimeout(current, 0); });
    setTimeout(current, 0);
  } else if (page === "Гайд" && "IntersectionObserver" in window) {
    var steps = Array.prototype.slice.call(document.querySelectorAll(".step[id]")), visible = {};
    var io = new IntersectionObserver(function (entries) {
      entries.forEach(function (e) { visible[e.target.id] = e.isIntersecting; });
      var cur = steps.filter(function (s) { return visible[s.id]; })[0];
      if (!cur) { render([]); return; }
      render([{ text: clean(cur.querySelector("h2").textContent), href: "#" + cur.id }]);
    }, { rootMargin: "-120px 0px -55% 0px" });
    steps.forEach(function (s) { io.observe(s); });
  }
})();
