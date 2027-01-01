// Presses one of the site's own buttons for something the person just tapped in the app.
// Runs as a function body with `request`. Returns "done", "already" if there was nothing to
// change, "unsure" if the site didn't show the change, or "missing" if it couldn't find the button and so did nothing.
// The `data-testid` names are the classic design's; the others are the new one's.
const until = async (find, seconds) => {
  for (const end = Date.now() + seconds * 1000; ; ) {
    const found = find();
    if (found) return found;
    if (Date.now() > end) return null;
    await new Promise((done) => setTimeout(done, 100));
  }
};
const first = (...selectors) => document.querySelector(selectors.join(","));

const inTweet = (off, on, role) => () => {
  const link = new RegExp(`^(https://(x|twitter)\\.com)?/\\w+/status/${request.id}$`);
  const tweet = [...document.querySelectorAll("article")].find((article) =>
    [...article.querySelectorAll("a[href]")].some((a) => link.test(a.getAttribute("href")) && a.closest("article") === article));
  if (!tweet) return null;
  const pressed = tweet.querySelector(`[data-testid="${on}"]`);
  const plain = tweet.querySelector(`[data-testid="${off}"]`);
  if (pressed || plain) return { isOn: !!pressed, button: pressed ?? plain };
  const button = tweet.querySelector(`button[data-engagement-action="${role}"], [data-engagement-action="${role}"] button`);
  if (!button) return null;
  const isOn = button.getAttribute("aria-pressed") === "true"
    || !!button.querySelector('[data-icon$="-fill"], use[href$="-fill"]');
  return { isOn, button };
};

const toggle = async (state, confirm) => {
  const now = await until(state, 15);
  if (!now) return "missing";
  if (now.isOn === request.on) return "already";
  now.button.click();
  if (confirm) {
    const button = await until(confirm, 5);
    if (!button) return "missing";
    button.click();
  }
  return (await until(() => state()?.isOn === request.on, 4)) ? "done" : "unsure";
};

switch (request.kind) {
  case "like": return toggle(inTweet("like", "unlike", "like"));
  case "bookmark": return toggle(inTweet("bookmark", "removeBookmark", "bookmark"));
  case "retweet":
    return toggle(inTweet("retweet", "unretweet", "retweet"), () =>
      request.on
        ? first('[data-testid="retweetConfirm"]', '[data-testid="repostConfirm"]', '[data-slot="xds-menu-content"] [role="menuitem"]')
        : first('[data-testid="unretweetConfirm"]', '[data-testid="unrepostConfirm"]', '[data-slot="xds-menu-content"] [role="menuitem"]'));
  case "follow":
    return toggle(() => {
      const on = first(`[data-testid="${request.id}-unfollow"]`);
      const button = on ?? first(`[data-testid="${request.id}-follow"]`);
      return button && { isOn: !!on, button };
    }, request.on ? null : () => first('[data-testid="confirmationSheetConfirm"]'));
  case "tweet": {
    const send = () => first('[data-testid="tweetButton"]');
    const ready = () => send() && !send().disabled && send().getAttribute("aria-disabled") !== "true";
    if (!(await until(send, 15))) return "missing";
    if (request.files.length) {
      const input = await until(() => first('input[data-testid="fileInput"]'), 5);
      if (!input) return "missing";
      const transfer = new DataTransfer();
      for (const { name, type, data } of request.files) {
        transfer.items.add(new File([Uint8Array.from(atob(data), (c) => c.charCodeAt(0))], name, { type }));
      }
      input.files = transfer.files;
      input.dispatchEvent(new Event("change", { bubbles: true }));
      if (!(await until(() => first('[data-testid="attachments"]'), 20))) return "missing";
    }
    // Stays disabled while pictures and video upload.
    if (!(await until(ready, request.files.length ? 180 : 10))) return "missing";
    send().click();
    return "done";
  }
}
return "missing";
