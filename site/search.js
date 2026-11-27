// Поиск по сайту в шапке: шаги гайда, вопросы и разделы главной.
// Индекс строится из самих страниц при первом фокусе — отдельного файла поддерживать не нужно.
(function () {
  // Метка версии из адреса самого скрипта: внутренние ссылки ведут на свежие страницы, а не на кеш браузера.
  var V = ((document.currentScript && document.currentScript.src.match(/[?&]v=([0-9a-f]+)/)) || [])[1] || "";
  function u(p) { return V ? p.replace(/^(\.\/|[a-z]+\.html)/, function (m) { return m + "?v=" + V; }) : p; }
  var box = document.querySelector(".search-box");
  if (!box) return;
  var input = box.querySelector("input"), panel = box.querySelector(".search-results");
  var index = null, loading = null, active = -1, shown = [];

  function norm(s) { return (s || "").toLowerCase().replace(/ё/g, "е").replace(/\s+/g, " ").trim(); }

  function collect(doc, page) {
    var items = [];
    if (page === "faq.html") {
      doc.querySelectorAll("details[id]").forEach(function (d) {
        var sum = d.querySelector("summary");
        var group = d.closest("[data-group]");
        var h = group && group.querySelector("h2");
        items.push({ title: sum ? sum.textContent.trim() : "", section: "Вопросы" + (h ? " · " + h.textContent.replace(/^\W+/, "").trim() : ""),
          text: d.textContent, href: "faq.html#" + d.id });
      });
    } else if (page === "guide.html") {
      doc.querySelectorAll(".step[id]").forEach(function (st) {
        var h = st.querySelector("h2");
        items.push({ title: h ? h.textContent.replace(/^\d+/, "").trim() : st.id, section: "Гайд",
          text: st.textContent, href: "guide.html#" + st.id });
      });
    } else {
      doc.querySelectorAll("section[id]").forEach(function (sec) {
        var h = sec.querySelector("h2");
        if (!h) return;
        items.push({ title: h.textContent.trim(), section: "Главная", text: sec.textContent, href: "./#" + sec.id });
      });
    }
    return items;
  }

  function load() {
    if (index) return Promise.resolve(index);
    if (loading) return loading;
    var pages = ["./", "guide.html", "faq.html"];
    loading = Promise.all(pages.map(function (p) {
      return fetch(u(p)).then(function (r) { return r.ok ? r.text() : ""; }).then(function (html) {
        var doc = new DOMParser().parseFromString(html, "text/html");
        return collect(doc, p === "./" ? "index" : p);
      }).catch(function () { return []; });
    })).then(function (lists) {
      index = [].concat.apply([], lists).map(function (it) {
        it.nTitle = norm(it.title); it.nText = norm(it.text); return it;
      });
      return index;
    });
    return loading;
  }

  function snippet(text, word) {
    var t = text.replace(/\s+/g, " ").trim(), i = norm(t).indexOf(word);
    if (i < 0) return t.slice(0, 110) + (t.length > 110 ? "…" : "");
    var from = Math.max(0, i - 40);
    return (from > 0 ? "…" : "") + t.slice(from, from + 120) + (from + 120 < t.length ? "…" : "");
  }

  function esc(s) { return s.replace(/[&<>"]/g, function (c) { return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]; }); }

  function render() {
    var words = norm(input.value).split(" ").filter(Boolean);
    if (!words.length) { panel.hidden = true; return; }
    load().then(function (idx) {
      shown = idx.map(function (it) {
        if (!words.every(function (w) { return it.nText.indexOf(w) >= 0 || it.nTitle.indexOf(w) >= 0; })) return null;
        var score = words.reduce(function (s, w) { return s + (it.nTitle.indexOf(w) >= 0 ? 3 : 1); }, 0);
        return { it: it, score: score };
      }).filter(Boolean).sort(function (a, b) { return b.score - a.score; }).slice(0, 8).map(function (x) { return x.it; });
      active = shown.length ? 0 : -1;
      if (!shown.length) {
        panel.innerHTML = '<div class="sr-empty">Ничего не нашлось. <a href="faq.html">Все вопросы →</a></div>';
      } else {
        panel.innerHTML = shown.map(function (it, i) {
          return '<a class="sr-item' + (i === active ? " on" : "") + '" href="' + u(it.href) + '">' +
            '<span class="sr-sec">' + esc(it.section) + '</span>' +
            '<span class="sr-title">' + esc(it.title) + '</span>' +
            '<span class="sr-snip">' + esc(snippet(it.text, words[0])) + '</span></a>';
        }).join("");
      }
      panel.hidden = false;
    });
  }

  function highlight() {
    panel.querySelectorAll(".sr-item").forEach(function (a, i) { a.classList.toggle("on", i === active); });
  }

  input.addEventListener("focus", function () { load(); if (input.value) render(); });
  input.addEventListener("input", render);
  input.addEventListener("keydown", function (e) {
    if (e.key === "ArrowDown" && shown.length) { active = (active + 1) % shown.length; highlight(); e.preventDefault(); }
    else if (e.key === "ArrowUp" && shown.length) { active = (active - 1 + shown.length) % shown.length; highlight(); e.preventDefault(); }
    else if (e.key === "Enter" && active >= 0 && shown[active]) { location.href = u(shown[active].href); }
    else if (e.key === "Escape") { panel.hidden = true; input.blur(); }
  });
  document.addEventListener("click", function (e) { if (!box.contains(e.target)) panel.hidden = true; });
  document.addEventListener("keydown", function (e) {
    if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "k") { e.preventDefault(); input.focus(); input.select(); }
  });

  // Переход на вопрос с другой страницы: раскрыть его.
  window.addEventListener("hashchange", function () {
    var t = location.hash && document.querySelector(location.hash);
    if (t && t.tagName === "DETAILS") { t.open = true; t.scrollIntoView({ block: "start" }); }
  });
})();
