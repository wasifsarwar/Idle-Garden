import {
  EmailAuthProvider, GoogleAuthProvider, isSignInWithEmailLink, linkWithCredential,
  linkWithPopup, reauthenticateWithCredential, sendSignInLinkToEmail,
  signInWithEmailAndPassword, signInWithEmailLink, signInWithPopup
} from "firebase/auth";

const authMessages = {
  "auth/quota-exceeded":"Today's email-link limit has been reached. Continue with Google or keep playing as a guest.",
  "auth/too-many-requests":"Please wait before requesting another link, or continue with Google.",
  "auth/popup-closed-by-user":"Google sign-in was canceled. Your garden is saved on this device.",
  "auth/cancelled-popup-request":"The sign-in window closed. Try again when ready.",
  "auth/popup-blocked":"Allow the sign-in popup or use an email link.",
  "auth/operation-not-supported-in-this-environment":"Open the game in Safari or Chrome, or use an email link.",
  "auth/credential-already-in-use":"That Google account already has a garden. Sign in to it separately or choose a different Google account.",
  "auth/email-already-in-use":"That email belongs to another account. Sign in to it separately to open that garden.",
  "auth/account-exists-with-different-credential":"Sign in to your existing garden first, then link Google to it.",
  "auth/user-mismatch":"This sign-in belongs to another account. Open the link using the matching account.",
  "auth/invalid-email":"Please enter a valid email address.",
  "auth/invalid-credential":"Check the email and password for your existing garden.",
  "auth/user-not-found":"Check the email and password for your existing garden.",
  "auth/wrong-password":"Check the email and password for your existing garden.",
  "auth/invalid-action-code":"This sign-in link has expired, was already used, or was opened with the wrong email. Request a fresh link or try the original email.",
  "auth/expired-action-code":"This link has expired. Close this window and request a new sign-in link.",
  "auth/network-request-failed":"Check your connection and try again.",
  "auth/unauthorized-domain":"This web address is unavailable for sign-in. Open the game on its official GitHub Pages URL."
};

export function createAccountProviders({auth, dialog, element, returnURL, emailCacheKey, setNotice, render}) {
  const authLink = isSignInWithEmailLink(auth, location.href) ? location.href : null;
  const google = new GoogleAuthProvider();
  google.setCustomParameters({prompt: "select_account"});

  let stagedGoogle;
  let busy = false;
  let finishLink;
  let confirming = Boolean(authLink);
  const beforePlay = confirming
    ? new Promise(resolve => { finishLink = resolve; })
    : Promise.resolve(false);

  function hasProvider(id) {
    return auth.currentUser?.providerData.some(provider => provider.providerId === id);
  }

  function storedRequest() {
    try {
      return JSON.parse(localStorage.getItem(emailCacheKey)) || {};
    } catch {
      return {};
    }
  }

  function storeRequest(request) {
    try {
      if (request) localStorage.setItem(emailCacheKey, JSON.stringify(request));
      else localStorage.removeItem(emailCacheKey);
    } catch { /* The player can still enter the email when the link opens. */ }
  }

  async function authenticate(action) {
    if (busy) return;
    busy = true;
    setNotice("Connecting…");
    render();
    try {
      await action();
    } catch (error) {
      setNotice(authMessages[error.code] || "Sign-in could not finish. Try again or use the other sign-in method.");
    } finally {
      busy = false;
      render();
    }
  }

  async function googleSignIn(link) {
    const user = auth.currentUser;
    try {
      if (link && user) {
        await linkWithPopup(user, google);
        setNotice("Google is now linked to this garden.");
      } else {
        await signInWithPopup(auth, google);
        setNotice("");
      }
      stagedGoogle = null;
    } catch (error) {
      if (error.code === "auth/account-exists-with-different-credential") {
        stagedGoogle = {
          email: error.customData?.email?.toLowerCase(),
          credential: GoogleAuthProvider.credentialFromError(error)
        };
      }
      throw error;
    }
  }

  async function linkStagedGoogle(user) {
    const pending = stagedGoogle;
    stagedGoogle = null;
    if (pending?.credential && pending.email === user.email?.toLowerCase()) {
      await linkWithCredential(user, pending.credential);
      setNotice("Google is now linked to this garden.");
    }
  }

  async function legacySignIn() {
    const email = element("legacy-email").value.trim();
    const password = element("password");
    const {user} = await signInWithEmailAndPassword(auth, email, password.value);
    password.value = "";
    element("legacy").open = false;
    setNotice("");
    await linkStagedGoogle(user);
  }

  async function requestLink(email) {
    if (Date.now() - (storedRequest().sent || 0) < 60_000) {
      setNotice("A link was sent recently. Check your inbox or try again in one minute.");
      return;
    }
    await sendSignInLinkToEmail(auth, email, {url: returnURL.href, handleCodeInApp: true});
    storeRequest({email, sent: Date.now(), uid: auth.currentUser?.uid || ""});
    setNotice("Check your inbox for your garden sign-in link.");
  }

  function endLink(completed) {
    if (!confirming) return;
    confirming = false;
    history.replaceState(null, "", returnURL);
    finishLink(completed);
    render();
  }

  async function completeLink(email) {
    await auth.authStateReady();
    const existing = auth.currentUser;
    const address = email.toLowerCase();
    if (existing?.email && existing.email.toLowerCase() !== address) {
      setNotice("This browser is signed in to another garden. Open the link in a signed-out browser or sign out of that garden first.");
      return;
    }
    const request = storedRequest();
    if (request.uid && request.email?.toLowerCase() === address && existing && existing.uid !== request.uid) {
      setNotice("Open this link in the garden that requested it.");
      return;
    }

    let result;
    if (existing) {
      const credential = EmailAuthProvider.credentialWithLink(email, authLink);
      const verify = hasProvider("password") ? reauthenticateWithCredential : linkWithCredential;
      result = await verify(existing, credential);
    } else {
      result = await signInWithEmailLink(auth, email, authLink);
    }
    storeRequest(null);
    await linkStagedGoogle(result.user);
    setNotice("");
    endLink(true);
    dialog.close();
  }

  function onSubmit(id, action) {
    element(id).onsubmit = event => {
      event.preventDefault();
      void authenticate(action);
    };
  }

  function bind() {
    element("google").onclick = () => authenticate(() => googleSignIn(false));
    element("link-google").onclick = () => authenticate(() => googleSignIn(true));
    element("link-email").onclick = () => authenticate(() => requestLink(auth.currentUser.email));
    onSubmit("legacy-form", legacySignIn);
    onSubmit("email-form", () => requestLink(element("email").value.trim()));
    onSubmit("confirm", () => completeLink(element("confirm-email").value.trim()));
    dialog.addEventListener("close", () => endLink(false));

    if (!confirming) return;
    dialog.showModal();
    setNotice("Confirm the address this sign-in link was sent to.");
    render();
    const saved = storedRequest();
    if (saved.email && Date.now() - saved.sent < 24 * 60 * 60 * 1000) {
      element("confirm-email").value = saved.email;
      void authenticate(() => completeLink(saved.email));
    }
  }

  return {bind, beforePlay, hasProvider, get busy() { return busy; }, get confirming() { return confirming; }};
}
