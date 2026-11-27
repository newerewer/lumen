// На главной пункт «Как работает» выделяется, когда раздел «Как это работает» на экране;
// в остальное время выделена «Главная».
(function () {
  var how = document.getElementById("how");
  var home = document.querySelector('.nav nav a[data-nav="home"]');
  var link = document.querySelector('.nav nav a[data-nav="how"]');
  if (!how || !home || !link || !("IntersectionObserver" in window)) return;

  function set(onHow) {
    [[home, !onHow], [link, onHow]].forEach(function (p) {
      p[0].classList.toggle("active", p[1]);
      if (p[1]) p[0].setAttribute("aria-current", "page"); else p[0].removeAttribute("aria-current");
    });
  }
  new IntersectionObserver(function (entries) {
    set(entries[0].isIntersecting);
  }, { rootMargin: "-45% 0px -45% 0px" }).observe(how);
})();
