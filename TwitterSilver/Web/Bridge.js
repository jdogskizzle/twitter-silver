// Runs inside x.com before the site's own code. Copies the JSON the site
// fetches for itself to the app. It never makes requests of its own.
(() => {
  const handler = window.webkit?.messageHandlers?.silver;
  if (!handler || window.__silverInstalled) return;
  window.__silverInstalled = true;

  const wanted = new Set([
    "HomeTimeline", "HomeLatestTimeline", "TweetDetail", "SearchTimeline",
    "UserByScreenName", "UserTweets", "UserTweetsAndReplies", "UserMedia",
  ]);

  const operation = (url) => {
    const name = /\/graphql\/[^/]+\/(\w+)/.exec(url)?.[1];
    return wanted.has(name) ? name : null;
  };

  const send = (url, status, requestBody, body) => {
    handler.postMessage({
      kind: "response",
      operation: operation(url),
      url: String(url),
      status,
      requestBody: typeof requestBody === "string" ? requestBody : null,
      body: body ?? "",
    });
  };

  const originalFetch = window.fetch;
  window.fetch = function (input, init) {
    const result = originalFetch.apply(this, arguments);
    const url = input instanceof Request ? input.url : String(input);
    if (operation(url)) {
      // Attached before the site's own handlers, so the body is still unread.
      result
        .then((response) => response.clone().text().then((body) => send(url, response.status, init?.body, body)))
        .catch(() => {});
    }
    return result;
  };

  const { open, send: originalSend } = XMLHttpRequest.prototype;
  const urls = new WeakMap();
  XMLHttpRequest.prototype.open = function (method, url) {
    urls.set(this, String(url));
    return open.apply(this, arguments);
  };
  XMLHttpRequest.prototype.send = function (body) {
    const url = urls.get(this);
    if (url && operation(url)) {
      this.addEventListener("load", () => {
        const text = this.responseType === "json" ? JSON.stringify(this.response)
          : this.responseType === "" || this.responseType === "text" ? this.responseText : null;
        if (text !== null) send(url, this.status, body, text);
      });
    }
    return originalSend.apply(this, arguments);
  };

  document.addEventListener("DOMContentLoaded", () => {
    const state = window.__INITIAL_STATE__;
    const handle = state?.entities?.users?.entities?.[state?.session?.user_id]?.screen_name;
    if (handle) handler.postMessage({ kind: "viewer", handle });
  });
})();
