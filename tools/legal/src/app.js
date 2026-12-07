(function () {
  "use strict";

  // Inside the game, the CubieWebView Android plugin exposes window.CubieApp.
  // In a normal browser, fall back to the previous page.
  function goBack() {
    if (window.CubieApp && typeof window.CubieApp.close === "function") {
      window.CubieApp.close();
    } else {
      history.back();
    }
  }

  var buttons = document.querySelectorAll("[data-action='back']");
  for (var i = 0; i < buttons.length; i++) {
    buttons[i].addEventListener("click", goBack);
  }

  document.addEventListener("keydown", function (event) {
    if (event.key === "Escape") {
      goBack();
    }
  });
})();
