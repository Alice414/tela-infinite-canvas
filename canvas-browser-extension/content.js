(() => {
  'use strict';

  const CANVAS_VERSION = '20261217j';
  const CSS_URL = `/static/tela-canvas.css?v=${CANVAS_VERSION}`;
  const JS_URL = `/static/tela-canvas.js?v=${CANVAS_VERSION}`;
  const STATE_HOOK_ID = 'tela-canvas-state-hook';
  const CSS_ID = 'tela-canvas-extension-css';
  const JS_ID = 'tela-canvas-extension-js';
  const BUTTON_ID = 'tab-canvas';

  function injectStateHook() {
    if (document.getElementById(STATE_HOOK_ID)) return;
    const hook = document.createElement('script');
    hook.id = STATE_HOOK_ID;
    hook.textContent = `
      (function () {
        if (window.__telaStateHookInstalled) return;
        window.__telaStateHookInstalled = true;
        var capturedState = null;
        Object.defineProperty(window, '__telaState', {
          configurable: true,
          enumerable: true,
          get: function () { return capturedState; },
          set: function (value) { capturedState = value; }
        });
      })();
    `;
    (document.head || document.documentElement).appendChild(hook);
    hook.remove();
  }

  function injectAssets() {
    if (!document.getElementById(CSS_ID)) {
      const link = document.createElement('link');
      link.id = CSS_ID;
      link.rel = 'stylesheet';
      link.href = CSS_URL;
      document.head.appendChild(link);
    }

    if (!document.getElementById(JS_ID)) {
      const script = document.createElement('script');
      script.id = JS_ID;
      script.src = JS_URL;
      script.async = false;
      document.head.appendChild(script);
    }
  }

  function injectButton() {
    const nav = document.querySelector('.task-tabs');
    if (!nav || document.getElementById(BUTTON_ID)) return;

    const button = document.createElement('button');
    button.id = BUTTON_ID;
    button.className = 'task-tab';
    button.title = 'LibTV 风格无限画布';
    button.textContent = '∞ 无限画布';
    button.setAttribute('onclick', 'if (typeof window.openTelaCanvas === "function") window.openTelaCanvas();');
    nav.appendChild(button);
  }

  function boot() {
    injectAssets();
    injectButton();
  }

  injectStateHook();

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', boot, { once: true });
  } else {
    boot();
  }

  new MutationObserver(() => {
    if (!document.getElementById(BUTTON_ID)) injectButton();
  }).observe(document.documentElement, {
    childList: true,
    subtree: true
  });
})();
