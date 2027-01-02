// Runs inside x.com before the site's own code. Copies the JSON the site fetches for
// itself to the app. The only request it makes is the one in `__silverAbout`.
(() => {
  const handler = window.webkit?.messageHandlers?.silver;
  if (!handler || window.__silverInstalled) return;
  window.__silverInstalled = true;

  const wanted = new Set([
    "HomeTimeline", "HomeLatestTimeline", "TweetDetail", "SearchTimeline",
    "UserByScreenName", "UserTweets", "UserTweetsAndReplies", "UserMedia", "Likes",
    "UserOriginalsTimeline", "UserRepliesTimeline", "UserVideoTimeline",
    "ExplorePage", "GenericTimelineById", "NotificationsTimeline", "Bookmarks",
    "ListsManagementPageTimeline", "CombinedLists", "ListOwnerships", "ListLatestTweetsTimeline",
    "CommunityTweetsTimeline", "Followers", "Following", "Retweeters", "Favoriters",
    "ImmersiveMedia",
    "FavoriteTweet", "UnfavoriteTweet", "CreateRetweet", "DeleteRetweet",
    "CreateBookmark", "DeleteBookmark", "CreateTweet", "CreateNoteTweet",
  ]);

  const operation = (url) => {
    if (/badge_?count/i.test(url)) return "Badges";
    const rest = /\/1\.1\/(friendships\/(?:create|destroy))\.json/.exec(url)?.[1];
    if (rest) return rest;
    // The site's new design adds "Query" to some names.
    const name = /\/graphql\/[^/]+\/(\w+)/.exec(url)?.[1]?.replace(/(Query|Mutation)$/, "");
    return wanted.has(name) ? name : null;
  };

  const post = (name, url, status, requestBody, body) => {
    handler.postMessage({
      kind: "response", operation: name, url: String(url), status,
      requestBody: typeof requestBody === "string" ? requestBody : null,
      body: body ?? "",
    });
  };

  // Says that the site has asked for something, as an answer can take a while.
  const postAsked = (name, url, requestBody) => {
    if (name === "Badges") return;
    handler.postMessage({
      kind: "request", operation: name, url: String(url),
      requestBody: typeof requestBody === "string" ? requestBody : null,
    });
  };

  // What the site puts on its own requests, for `__silverAbout`.
  let authorization = null;
  const noteHeader = (url, name, value) => {
    if (/\/graphql\//.test(url) && String(name).toLowerCase() === "authorization") authorization = String(value);
  };

  const originalFetch = window.fetch;
  window.fetch = function (input, init) {
    const result = originalFetch.apply(this, arguments);
    const url = input instanceof Request ? input.url : String(input);
    try {
      const headers = init?.headers ?? (input instanceof Request ? input.headers : null);
      if (headers) new Headers(headers).forEach((value, name) => noteHeader(url, name, value));
    } catch {}
    const name = operation(url);
    if (name) {
      postAsked(name, url, init?.body);
      // Attached before the site's own handlers, so the body is still unread.
      result
        .then((response) => response.clone().text().then((body) => post(name, url, response.status, init?.body, body)))
        .catch(() => {});
    }
    return result;
  };

  const { open, send: originalSend, setRequestHeader } = XMLHttpRequest.prototype;
  const urls = new WeakMap();
  XMLHttpRequest.prototype.open = function (method, url) {
    urls.set(this, String(url));
    return open.apply(this, arguments);
  };
  XMLHttpRequest.prototype.setRequestHeader = function (name, value) {
    noteHeader(urls.get(this) ?? "", name, value);
    return setRequestHeader.apply(this, arguments);
  };
  XMLHttpRequest.prototype.send = function (body) {
    const url = urls.get(this);
    const name = url && operation(url);
    if (name) {
      postAsked(name, url, body);
      this.addEventListener("load", () => {
        const text = this.responseType === "json" ? JSON.stringify(this.response)
          : this.responseType === "" || this.responseType === "text" ? this.responseText : null;
        if (text !== null) post(name, url, this.status, body, text);
      });
    }
    return originalSend.apply(this, arguments);
  };

  // The same question "About this account" asks. Called once for each account whose flag is shown.
  window.__silverAbout = async (handle) => {
    const csrf = /(?:^|; )ct0=([^;]+)/.exec(document.cookie)?.[1];
    if (!authorization || !csrf) return null;
    const variables = encodeURIComponent(JSON.stringify({ screenName: handle }));
    const response = await originalFetch(
      `https://x.com/i/api/graphql/XRqGa7EeokUU5kppkh13EA/AboutAccountQuery?variables=${variables}`,
      {
        credentials: "include",
        headers: {
          authorization, "x-csrf-token": csrf, "x-twitter-active-user": "yes",
          "x-twitter-auth-type": "OAuth2Session", "accept-language": "en-US",
        },
      });
    const reset = Number(response.headers.get("x-rate-limit-reset"));
    return { status: response.status, reset: reset || null, body: await response.text() };
  };

  // The site's new design writes the first results into the page, as JSON inside string literals.
  const embedded = /"(\{(?:[^"\\]|\\.)*\})"/g;
  const readEmbedded = () => {
    for (const script of document.scripts) {
      if (script.src || script.type === "application/json" || !script.textContent.includes("__typename")) continue;
      for (const [, literal] of script.textContent.matchAll(embedded)) {
        if (!literal.includes("__typename")) continue;
        try {
          const text = JSON.parse(`"${literal}"`);
          JSON.parse(text);
          post("Embedded", location.href, 200, null, text);
        } catch {}
      }
    }
  };

  document.addEventListener("DOMContentLoaded", () => {
    const state = window.__INITIAL_STATE__;
    const handle = state?.entities?.users?.entities?.[state?.session?.user_id]?.screen_name;
    if (handle) handler.postMessage({ kind: "viewer", handle });
    readEmbedded();
  });
})();
