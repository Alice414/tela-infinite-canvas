(() => {
  'use strict';

  const CANVAS_VERSION = '20261217q';
  const CSS_URL = `/static/tela-canvas.css?v=${CANVAS_VERSION}`;
  const JS_URL = `/static/tela-canvas.js?v=${CANVAS_VERSION}`;
  const STATE_HOOK_ID = 'tela-canvas-state-hook';
  const CSS_ID = 'tela-canvas-extension-css';
  const JS_ID = 'tela-canvas-extension-js';
  const BUTTON_ID = 'tab-canvas';
  const FAB_ID = 'tc-floating-entry';
  let observerTimer = 0;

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

  function isCanvasPage() {
    return /\/static\/canvas\.html(?:[?#]|$)/i.test(location.pathname + location.search);
  }

  function canvasOverlayIsOpen() {
    const overlay = document.getElementById('telaCanvasOverlay');
    if (!overlay) return false;
    const style = getComputedStyle(overlay);
    return style.display !== 'none' && style.visibility !== 'hidden' && style.opacity !== '0';
  }

  function openCanvas(event) {
    if (event) {
      event.preventDefault();
      event.stopPropagation();
    }

    if (typeof window.openTelaCanvas === 'function') {
      try {
        window.openTelaCanvas();
        return;
      } catch (_) {
        // 画布脚本异常时，下面的独立页面兜底仍可打开。
      }
    }

    const url = new URL('/static/canvas.html', location.origin).toString();
    window.open(url, '_blank', 'noopener');
  }

  function createFloatingButton() {
    const old = document.getElementById(FAB_ID);
    if (old) old.remove();

    const fab = document.createElement('button');
    fab.id = FAB_ID;
    fab.type = 'button';
    fab.title = '打开 Tela 无限画布';
    fab.textContent = '∞ 画布';
    fab.setAttribute('aria-label', '打开 Tela 无限画布');
    fab.style.cssText = [
      'position:fixed',
      'right:18px',
      'bottom:18px',
      'z-index:2147483646',
      'padding:11px 18px',
      'border-radius:999px',
      'border:1px solid rgba(151,166,255,.55)',
      'background:linear-gradient(135deg,#5b6cff,#8a5cff)',
      'color:#fff',
      'font:700 14px/1 system-ui,"Microsoft YaHei",sans-serif',
      'box-shadow:0 12px 34px rgba(65,75,220,.42)',
      'cursor:pointer',
      'display:inline-flex',
      'align-items:center',
      'gap:6px'
    ].join(';');
    fab.addEventListener('click', openCanvas);
    (document.body || document.documentElement).appendChild(fab);
    return fab;
  }

  function ensureFloatingButton() {
    if (isCanvasPage() || canvasOverlayIsOpen()) {
      const fab = document.getElementById(FAB_ID);
      if (fab) fab.style.display = 'none';
      return;
    }

    let fab = document.getElementById(FAB_ID);
    if (!fab) fab = createFloatingButton();
    fab.style.display = 'inline-flex';
  }

  function ensureNavButton() {
    const nav = document.querySelector('.task-tabs') || document.querySelector('nav');
    if (!nav) return;

    let button = document.getElementById(BUTTON_ID);
    if (!button) {
      button = document.createElement('button');
      button.id = BUTTON_ID;
      button.type = 'button';
      button.className = 'task-tab';
      button.title = '打开 Tela 无限画布';
      button.textContent = '∞ 无限画布';
      button.addEventListener('click', openCanvas);
      nav.appendChild(button);
    }

    button.style.display = '';
    button.style.visibility = 'visible';
    button.style.opacity = '1';
  }

  function refreshEntry() {
    ensureNavButton();
    ensureFloatingButton();
  }

  function scheduleRefresh() {
    if (observerTimer) clearTimeout(observerTimer);
    observerTimer = setTimeout(refreshEntry, 120);
  }

  function boot() {
    injectStateHook();
    injectAssets();
    refreshEntry();
    setInterval(refreshEntry, 1000);

    new MutationObserver(scheduleRefresh).observe(document.documentElement, {
      childList: true,
      subtree: true,
      attributes: true,
      attributeFilter: ['style', 'class']
    });
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', boot, { once: true });
  } else {
    boot();
  }
})();
