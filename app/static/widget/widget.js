/*! ProxyPerk Chat widget v0.2.1 — framework-free, single <script> embed.
 * Fixes vs first bootstrap: heartbeat events ignored; optimistic sends no longer
 * poison lastId; hidden tab / closed panel = ZERO chat requests; CSS auto-injected.
 * NOTE: identity form, uploads, verification UI land with Phase 1 API completion.
 */
(function () {
  'use strict';
  var SCRIPT = document.currentScript;
  var API = (SCRIPT && SCRIPT.dataset.api) || window.PROXYPERK_CHAT_API || '/api/v1';
  var SITE_KEY = (SCRIPT && SCRIPT.dataset.siteKey) || window.PROXYPERK_CHAT_SITE_KEY || 'default';

  if (SCRIPT && SCRIPT.src && !document.getElementById('pp-chat-css')) {
    var l = document.createElement('link');
    l.id = 'pp-chat-css'; l.rel = 'stylesheet';
    l.href = SCRIPT.src.replace(/widget\.js(\?.*)?$/, 'widget.css');
    document.head.appendChild(l);
  }

  class PPChat {
    constructor() {
      this.isOpen = false;
      this.token = localStorage.getItem('pp_visitor_token');
      this.cid = null;
      this.es = null;
      this.pollTimer = null;
      this.lastId = 0;
      this.render();
      this.bind();
      if (new URLSearchParams(location.search).get('pp_chat') === 'open') this.open();
    }

    render() {
      var b = document.createElement('button');
      b.id = 'pp-chat-launcher';
      b.setAttribute('aria-label', 'Open chat');
      b.setAttribute('aria-expanded', 'false');
      b.innerHTML = '<svg width="24" height="24" fill="none" stroke="currentColor" viewBox="0 0 24 24" aria-hidden="true"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M8 10h.01M12 10h.01M16 10h.01M9 16H5a2 2 0 01-2-2V6a2 2 0 012-2h14a2 2 0 012 2v8a2 2 0 01-2 2h-5l-5 5v-5z"/></svg>';
      document.body.appendChild(b);

      var p = document.createElement('div');
      p.id = 'pp-chat-panel';
      p.hidden = true;
      p.setAttribute('role', 'dialog');
      p.setAttribute('aria-modal', 'true');
      p.setAttribute('aria-label', 'Chat with us');
      p.innerHTML =
        '<header><span>Chat with us</span><button id="pp-chat-close" aria-label="Close chat">&times;</button></header>' +
        '<div id="pp-chat-messages" aria-live="polite"></div>' +
        '<form id="pp-chat-form"><input id="pp-chat-input" type="text" placeholder="Type a message..." autocomplete="off" required /><button type="submit" aria-label="Send">&#10148;</button></form>';
      document.body.appendChild(p);
    }

    bind() {
      var self = this;
      document.getElementById('pp-chat-launcher').addEventListener('click', function () { self.toggle(); });
      document.getElementById('pp-chat-close').addEventListener('click', function () { self.close(); });
      document.getElementById('pp-chat-form').addEventListener('submit', function (e) {
        e.preventDefault();
        var inp = document.getElementById('pp-chat-input');
        self.send(inp.value);
        inp.value = '';
        inp.focus();
      });
      document.addEventListener('keydown', function (e) {
        if (e.key === 'Escape' && self.isOpen) self.close();
      });
      // Hidden tab = zero chat requests (acceptance criterion).
      document.addEventListener('visibilitychange', function () {
        if (document.hidden) { self.disconnect(); self.stopPolling(); }
        else if (self.isOpen) { self.connect(); }
      });
    }

    emit(name) { document.dispatchEvent(new CustomEvent('pp-chat:' + name)); }
    toggle() { this.isOpen ? this.close() : this.open(); this.emit('toggle'); }

    async open() {
      if (this.isOpen) return;
      this.isOpen = true;
      document.getElementById('pp-chat-panel').hidden = false;
      document.getElementById('pp-chat-launcher').setAttribute('aria-expanded', 'true');
      document.getElementById('pp-chat-input').focus();
      this.emit('open');
      await this.ensureToken();   // lazy handshake: closed widget never calls the API
      this.connect();
    }

    close() {
      if (!this.isOpen) return;
      this.isOpen = false;
      document.getElementById('pp-chat-panel').hidden = true;
      document.getElementById('pp-chat-launcher').setAttribute('aria-expanded', 'false');
      document.getElementById('pp-chat-launcher').focus();
      this.disconnect();
      this.stopPolling();
      this.emit('close');
    }

    async ensureToken() {
      if (this.token) return;
      try {
        var r = await fetch(API + '/visitor/handshake', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          credentials: 'include',
          body: JSON.stringify({ site_key: SITE_KEY })
        });
        var d = await r.json();
        this.token = d.visitor_token;
        localStorage.setItem('pp_visitor_token', this.token);
      } catch (e) { /* offline: retry on next open */ }
    }

    connect() {
      if (!this.isOpen || document.hidden || this.es || this.pollTimer) return;
      var self = this;
      if (window.EventSource && this.token) {
        this.es = new EventSource(API + '/visitor/stream?token=' + encodeURIComponent(this.token));
        this.es.onmessage = function (e) {
          try { self.onMessage(JSON.parse(e.data)); } catch (err) { /* ignore malformed */ }
        };
        this.es.onerror = function () {
          self.disconnect();
          self.startPolling(); // fallback: 25s long-poll on same service
        };
      } else {
        this.startPolling();
      }
    }

    disconnect() { if (this.es) { this.es.close(); this.es = null; } }
    stopPolling() { if (this.pollTimer) { clearTimeout(this.pollTimer); this.pollTimer = null; } }

    startPolling() {
      if (!this.isOpen || document.hidden || this.pollTimer) return;
      var self = this;
      fetch(API + '/visitor/poll?after_id=' + this.lastId + '&token=' + encodeURIComponent(this.token || ''))
        .then(function (r) { return r.json(); })
        .then(function (d) {
          (d.messages || []).forEach(function (m) { self.onMessage(m); });
          self.pollTimer = setTimeout(function () { self.pollTimer = null; self.startPolling(); }, 100);
        })
        .catch(function () {
          self.pollTimer = setTimeout(function () { self.pollTimer = null; self.startPolling(); }, 5000);
        });
    }

    onMessage(m) {
      // Ignore heartbeats / events without a numeric server id (bug fix).
      if (!m || m.type === 'heartbeat' || typeof m.id !== 'number') return;
      if (m.id <= this.lastId) return;
      this.lastId = m.id;
      this.renderMsg(m.sender, m.body);
    }

    renderMsg(sender, body) {
      var c = document.getElementById('pp-chat-messages');
      var d = document.createElement('div');
      d.className = 'pp-msg pp-msg-' + (sender || 'system');
      d.textContent = body;
      c.appendChild(d);
      c.scrollTop = c.scrollHeight;
    }

    async send(body) {
      body = (body || '').trim();
      if (!body) return;
      await this.ensureToken();
      this.renderMsg('visitor', body); // optimistic — does NOT touch lastId (bug fix)
      try {
        if (this.cid === null) {
          var rs = await fetch(API + '/visitor/start', {
            method: 'POST', headers: { 'Content-Type': 'application/json' }, credentials: 'include',
            body: JSON.stringify({ visitor_token: this.token, page_url: location.href })
          });
          var ds = await rs.json();
          this.cid = ds.conversation_id; // may be null while backend is stubbed
        }
        await fetch(API + '/visitor/send', {
          method: 'POST', headers: { 'Content-Type': 'application/json' }, credentials: 'include',
          body: JSON.stringify({ visitor_token: this.token, conversation_id: this.cid, body: body })
        });
      } catch (e) { /* TODO: queue + retry with visible failure state */ }
    }
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', function () { new PPChat(); });
  } else {
    new PPChat();
  }
})();
