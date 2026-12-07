// The requesting tab and the email callback can run concurrently on the same origin.
export function createEmailLinkRequests(key, storage = () => localStorage) {
  function read() {
    try {
      return JSON.parse(storage().getItem(key)) || {};
    } catch {
      return {};
    }
  }

  function write(request) {
    try {
      if (request) storage().setItem(key, JSON.stringify(request));
      else storage().removeItem(key);
    } catch { /* The callback can ask the player to enter their email. */ }
  }

  function isCurrent(request) {
    const current = read();
    return current.id === request.id && current.email === request.email && current.sent === request.sent;
  }

  function clear(request) {
    if (isCurrent(request)) write(null);
  }

  async function send(email, uid, deliver) {
    const previous = read();
    const sent = Date.now();
    if (sent - (previous.sent || 0) < 60_000) return false;

    // The email can arrive before Firebase resolves deliver(). A second tab must
    // already know which address requested the link when it opens the callback.
    const request = {email, uid, sent, id: crypto.randomUUID()};
    write(request);
    try {
      await deliver();
      return true;
    } catch (error) {
      // A late failure must preserve a newer request or an already-consumed link.
      if (isCurrent(request)) write(previous.email ? previous : null);
      throw error;
    }
  }

  return {read, clear, send};
}
